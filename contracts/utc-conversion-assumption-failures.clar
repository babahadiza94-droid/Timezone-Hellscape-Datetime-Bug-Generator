;; title: utc-conversion-assumption-failures
;; version: 1.0.0
;; summary: Tracks UTC conversion failures and datetime storage anti-patterns
;; description: This contract monitors instances of poor datetime storage decisions,
;;              naive UTC conversions, and other datetime handling mistakes that
;;              plague production systems across different timezone contexts.

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-invalid-severity (err u201))
(define-constant err-invalid-type (err u202))
(define-constant err-not-found (err u203))
(define-constant err-invalid-environment (err u204))
(define-constant err-already-reported (err u205))
(define-constant err-contract-paused (err u206))

;; Failure type constants
(define-constant type-stored-as-string u1)
(define-constant type-naive-conversion u2)
(define-constant type-timezone-ignored u3)
(define-constant type-locale-assumption u4)
(define-constant type-epoch-confusion u5)
(define-constant type-format-inconsistency u6)

;; Environment constants
(define-constant env-development u1)
(define-constant env-staging u2)
(define-constant env-production u3)

;; Severity levels
(define-constant severity-low u1)
(define-constant severity-medium u2)
(define-constant severity-high u3)
(define-constant severity-critical u4)
(define-constant severity-catastrophic u5)

;; Maximum values
(define-constant max-description-length u256)
(define-constant max-failures-per-user u1000)

;; data vars
(define-data-var total-failures uint u0)
(define-data-var critical-failures uint u0)
(define-data-var contract-paused bool false)
(define-data-var failure-counter uint u0)
(define-data-var total-reporters uint u0)

;; data maps

;; Main failure records
(define-map failure-records
  { failure-id: uint }
  {
    failure-type: uint,
    environment: uint,
    severity: uint,
    description: (string-utf8 256),
    reporter: principal,
    timestamp: uint,
    resolved: bool,
    resolution-notes: (optional (string-utf8 256))
  }
)

;; Aggregate statistics by failure type
(define-map failure-type-stats
  { failure-type: uint }
  {
    total-count: uint,
    dev-count: uint,
    staging-count: uint,
    production-count: uint,
    average-severity: uint,
    last-occurrence: uint
  }
)

;; Environment-specific failure tracking
(define-map environment-failures
  { environment: uint }
  {
    total-failures: uint,
    critical-count: uint,
    resolved-count: uint,
    unresolved-count: uint
  }
)

;; Reporter tracking
(define-map reporter-stats
  { reporter: principal }
  {
    total-reports: uint,
    first-report: uint,
    last-report: uint,
    reliability-score: uint
  }
)

;; Failure pattern tracking (by type and environment combination)
(define-map failure-patterns
  { failure-type: uint, environment: uint }
  {
    occurrence-count: uint,
    severity-sum: uint,
    first-seen: uint,
    last-seen: uint
  }
)

;; public functions

;; Record a UTC conversion failure
(define-public (record-failure
    (failure-type uint)
    (environment uint)
    (severity uint)
    (description (string-utf8 256)))
  (let
    (
      (failure-id (+ (var-get failure-counter) u1))
      (reporter tx-sender)
    )
    ;; Validations
    (asserts! (not (var-get contract-paused)) err-contract-paused)
    (asserts! (and (>= failure-type u1) (<= failure-type u6)) err-invalid-type)
    (asserts! (and (>= environment u1) (<= environment u3)) err-invalid-environment)
    (asserts! (and (>= severity u1) (<= severity u5)) err-invalid-severity)
    
    ;; Update failure counter
    (var-set failure-counter failure-id)
    
    ;; Store failure record
    (map-set failure-records
      { failure-id: failure-id }
      {
        failure-type: failure-type,
        environment: environment,
        severity: severity,
        description: description,
        reporter: reporter,
        timestamp: stacks-block-height,
        resolved: false,
        resolution-notes: none
      }
    )
    
    ;; Update failure type statistics
    (update-type-stats failure-type environment severity)
    
    ;; Update environment statistics
    (update-environment-stats environment severity)
    
    ;; Update reporter statistics
    (update-reporter-stats reporter)
    
    ;; Update failure patterns
    (update-failure-patterns failure-type environment severity)
    
    ;; Update global counters
    (var-set total-failures (+ (var-get total-failures) u1))
    (if (>= severity severity-critical)
      (var-set critical-failures (+ (var-get critical-failures) u1))
      true
    )
    
    (ok failure-id)
  )
)

;; Mark a failure as resolved
(define-public (resolve-failure (failure-id uint) (resolution-notes (string-utf8 256)))
  (match (map-get? failure-records { failure-id: failure-id })
    failure-data
      (begin
        (asserts! (or (is-eq tx-sender contract-owner) (is-eq tx-sender (get reporter failure-data))) err-owner-only)
        (ok (map-set failure-records
          { failure-id: failure-id }
          (merge failure-data {
            resolved: true,
            resolution-notes: (some resolution-notes)
          })
        ))
      )
    err-not-found
  )
)

;; Pause/unpause the contract (owner only)
(define-public (set-contract-paused (paused bool))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (var-set contract-paused paused))
  )
)

;; Update reporter reliability score (owner only)
(define-public (update-reporter-reliability (reporter principal) (score uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (match (map-get? reporter-stats { reporter: reporter })
      stats (ok (map-set reporter-stats
        { reporter: reporter }
        (merge stats { reliability-score: score })
      ))
      err-not-found
    )
  )
)

;; read only functions

;; Get failure record by ID
(define-read-only (get-failure-record (failure-id uint))
  (ok (map-get? failure-records { failure-id: failure-id }))
)

;; Get failure type statistics
(define-read-only (get-type-stats (failure-type uint))
  (ok (map-get? failure-type-stats { failure-type: failure-type }))
)

;; Get environment statistics
(define-read-only (get-environment-stats (environment uint))
  (ok (map-get? environment-failures { environment: environment }))
)

;; Get reporter statistics
(define-read-only (get-reporter-stats (reporter principal))
  (ok (map-get? reporter-stats { reporter: reporter }))
)

;; Get failure pattern statistics
(define-read-only (get-failure-pattern (failure-type uint) (environment uint))
  (ok (map-get? failure-patterns { failure-type: failure-type, environment: environment }))
)

;; Get total failures
(define-read-only (get-total-failures)
  (ok (var-get total-failures))
)

;; Get critical failures count
(define-read-only (get-critical-failures)
  (ok (var-get critical-failures))
)

;; Get current failure counter
(define-read-only (get-failure-counter)
  (ok (var-get failure-counter))
)

;; Get contract paused status
(define-read-only (is-contract-paused)
  (ok (var-get contract-paused))
)

;; Calculate failure rate for a type
(define-read-only (get-failure-rate (failure-type uint))
  (match (map-get? failure-type-stats { failure-type: failure-type })
    stats
      (let
        (
          (type-total (get total-count stats))
          (global-total (var-get total-failures))
        )
        (ok (if (> global-total u0)
          (/ (* type-total u100) global-total)
          u0
        ))
      )
    (ok u0)
  )
)

;; Get production failure percentage
(define-read-only (get-production-failure-percentage)
  (match (map-get? environment-failures { environment: env-production })
    prod-stats
      (let
        (
          (prod-total (get total-failures prod-stats))
          (global-total (var-get total-failures))
        )
        (ok (if (> global-total u0)
          (/ (* prod-total u100) global-total)
          u0
        ))
      )
    (ok u0)
  )
)

;; private functions

;; Update failure type statistics
(define-private (update-type-stats (failure-type uint) (environment uint) (severity uint))
  (let
    (
      (existing (default-to
        { total-count: u0, dev-count: u0, staging-count: u0, production-count: u0, average-severity: u0, last-occurrence: u0 }
        (map-get? failure-type-stats { failure-type: failure-type })
      ))
      (new-total (+ (get total-count existing) u1))
      (new-dev (if (is-eq environment env-development) (+ (get dev-count existing) u1) (get dev-count existing)))
      (new-staging (if (is-eq environment env-staging) (+ (get staging-count existing) u1) (get staging-count existing)))
      (new-prod (if (is-eq environment env-production) (+ (get production-count existing) u1) (get production-count existing)))
      (severity-sum (+ (* (get average-severity existing) (get total-count existing)) severity))
      (new-avg (/ severity-sum new-total))
    )
    (map-set failure-type-stats
      { failure-type: failure-type }
      {
        total-count: new-total,
        dev-count: new-dev,
        staging-count: new-staging,
        production-count: new-prod,
        average-severity: new-avg,
        last-occurrence: stacks-block-height
      }
    )
  )
)

;; Update environment statistics
(define-private (update-environment-stats (environment uint) (severity uint))
  (let
    (
      (existing (default-to
        { total-failures: u0, critical-count: u0, resolved-count: u0, unresolved-count: u0 }
        (map-get? environment-failures { environment: environment })
      ))
      (is-critical (>= severity severity-critical))
    )
    (map-set environment-failures
      { environment: environment }
      {
        total-failures: (+ (get total-failures existing) u1),
        critical-count: (if is-critical (+ (get critical-count existing) u1) (get critical-count existing)),
        resolved-count: (get resolved-count existing),
        unresolved-count: (+ (get unresolved-count existing) u1)
      }
    )
  )
)

;; Update reporter statistics
(define-private (update-reporter-stats (reporter principal))
  (match (map-get? reporter-stats { reporter: reporter })
    existing
      (map-set reporter-stats
        { reporter: reporter }
        {
          total-reports: (+ (get total-reports existing) u1),
          first-report: (get first-report existing),
          last-report: stacks-block-height,
          reliability-score: (get reliability-score existing)
        }
      )
    (begin
      (var-set total-reporters (+ (var-get total-reporters) u1))
      (map-set reporter-stats
        { reporter: reporter }
        {
          total-reports: u1,
          first-report: stacks-block-height,
          last-report: stacks-block-height,
          reliability-score: u50
        }
      )
    )
  )
)

;; Update failure patterns
(define-private (update-failure-patterns (failure-type uint) (environment uint) (severity uint))
  (let
    (
      (existing (default-to
        { occurrence-count: u0, severity-sum: u0, first-seen: stacks-block-height, last-seen: u0 }
        (map-get? failure-patterns { failure-type: failure-type, environment: environment })
      ))
    )
    (map-set failure-patterns
      { failure-type: failure-type, environment: environment }
      {
        occurrence-count: (+ (get occurrence-count existing) u1),
        severity-sum: (+ (get severity-sum existing) severity),
        first-seen: (get first-seen existing),
        last-seen: stacks-block-height
      }
    )
  )
)

