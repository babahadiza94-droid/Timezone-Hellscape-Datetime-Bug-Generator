;; title: daylight-saving-panic-coefficient
;; version: 1.0.0
;; summary: Tracks and predicts incident rates during DST transitions
;; description: This contract monitors datetime-related bugs that occur during 
;;              March and November daylight saving time transitions, calculates
;;              panic coefficients, and provides predictive analytics.

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-invalid-year (err u101))
(define-constant err-invalid-timezone (err u102))
(define-constant err-not-found (err u103))
(define-constant err-invalid-month (err u104))
(define-constant err-invalid-severity (err u105))
(define-constant err-already-exists (err u106))
(define-constant err-invalid-count (err u107))

(define-constant month-march u3)
(define-constant month-november u11)
(define-constant max-incident-count u1000000)
(define-constant min-year u2020)
(define-constant max-year u2100)

;; data vars
(define-data-var total-incidents uint u0)
(define-data-var total-timezones uint u0)
(define-data-var contract-active bool true)

;; data maps
;; Stores DST incidents by year and timezone
(define-map dst-incidents
  { year: uint, timezone: (string-ascii 50) }
  {
    march-incidents: uint,
    november-incidents: uint,
    total-incidents: uint,
    panic-coefficient: uint,
    last-updated: uint
  }
)

;; Stores detailed incident records
(define-map incident-details
  { incident-id: uint }
  {
    year: uint,
    month: uint,
    timezone: (string-ascii 50),
    severity: uint,
    description: (string-utf8 256),
    reporter: principal,
    stacks-block-height: uint
  }
)

;; Maps timezone to its registration status
(define-map timezone-registry
  { timezone: (string-ascii 50) }
  {
    registered: bool,
    incident-count: uint,
    first-seen: uint
  }
)

;; Counter for incident IDs
(define-data-var incident-counter uint u0)

;; public functions

;; Register a new timezone
(define-public (register-timezone (timezone (string-ascii 50)))
  (let
    (
      (existing (map-get? timezone-registry { timezone: timezone }))
    )
    (asserts! (is-none existing) err-already-exists)
    (ok (map-set timezone-registry
      { timezone: timezone }
      {
        registered: true,
        incident-count: u0,
        first-seen: stacks-block-height
      }
    ))
  )
)

;; Record a DST incident
(define-public (record-dst-incident 
    (year uint) 
    (month uint)
    (timezone (string-ascii 50)) 
    (severity uint)
    (description (string-utf8 256)))
  (let
    (
      (incident-id (+ (var-get incident-counter) u1))
      (existing-data (default-to 
        { march-incidents: u0, november-incidents: u0, total-incidents: u0, panic-coefficient: u0, last-updated: u0 }
        (map-get? dst-incidents { year: year, timezone: timezone })
      ))
      (is-march (is-eq month month-march))
      (is-november (is-eq month month-november))
    )
    ;; Validations
    (asserts! (and (>= year min-year) (<= year max-year)) err-invalid-year)
    (asserts! (or is-march is-november) err-invalid-month)
    (asserts! (and (>= severity u1) (<= severity u5)) err-invalid-severity)
    (asserts! (var-get contract-active) err-owner-only)
    
    ;; Update incident counter
    (var-set incident-counter incident-id)
    
    ;; Store incident details
    (map-set incident-details
      { incident-id: incident-id }
      {
        year: year,
        month: month,
        timezone: timezone,
        severity: severity,
        description: description,
        reporter: tx-sender,
        stacks-block-height: stacks-block-height
      }
    )
    
    ;; Update DST incidents
    (let
      (
        (new-march (if is-march (+ (get march-incidents existing-data) u1) (get march-incidents existing-data)))
        (new-november (if is-november (+ (get november-incidents existing-data) u1) (get november-incidents existing-data)))
        (new-total (+ (get total-incidents existing-data) u1))
        (new-coefficient (calculate-panic-coefficient new-march new-november new-total severity))
      )
      (map-set dst-incidents
        { year: year, timezone: timezone }
        {
          march-incidents: new-march,
          november-incidents: new-november,
          total-incidents: new-total,
          panic-coefficient: new-coefficient,
          last-updated: stacks-block-height
        }
      )
    )
    
    ;; Update timezone registry
    (match (map-get? timezone-registry { timezone: timezone })
      tz-data (map-set timezone-registry
        { timezone: timezone }
        {
          registered: true,
          incident-count: (+ (get incident-count tz-data) u1),
          first-seen: (get first-seen tz-data)
        }
      )
      (map-set timezone-registry
        { timezone: timezone }
        {
          registered: true,
          incident-count: u1,
          first-seen: stacks-block-height
        }
      )
    )
    
    ;; Update global counter
    (var-set total-incidents (+ (var-get total-incidents) u1))
    
    (ok incident-id)
  )
)

;; Update panic coefficient manually (owner only)
(define-public (update-coefficient (year uint) (timezone (string-ascii 50)) (new-coefficient uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (and (>= year min-year) (<= year max-year)) err-invalid-year)
    
    (match (map-get? dst-incidents { year: year, timezone: timezone })
      incident-data (ok (map-set dst-incidents
        { year: year, timezone: timezone }
        (merge incident-data { panic-coefficient: new-coefficient, last-updated: stacks-block-height })
      ))
      err-not-found
    )
  )
)

;; Toggle contract active status (owner only)
(define-public (set-contract-status (active bool))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (var-set contract-active active))
  )
)

;; read only functions

;; Get panic coefficient for a specific year and timezone
(define-read-only (get-panic-coefficient (year uint) (timezone (string-ascii 50)))
  (ok (map-get? dst-incidents { year: year, timezone: timezone }))
)

;; Get incident details by ID
(define-read-only (get-incident-details (incident-id uint))
  (ok (map-get? incident-details { incident-id: incident-id }))
)

;; Get timezone information
(define-read-only (get-timezone-info (timezone (string-ascii 50)))
  (ok (map-get? timezone-registry { timezone: timezone }))
)

;; Get total incidents across all timezones
(define-read-only (get-total-incidents)
  (ok (var-get total-incidents))
)

;; Get current incident counter
(define-read-only (get-incident-counter)
  (ok (var-get incident-counter))
)

;; Get contract status
(define-read-only (get-contract-status)
  (ok (var-get contract-active))
)

;; Check if timezone is registered
(define-read-only (is-timezone-registered (timezone (string-ascii 50)))
  (ok (is-some (map-get? timezone-registry { timezone: timezone })))
)

;; Get March incidents for year and timezone
(define-read-only (get-march-incidents (year uint) (timezone (string-ascii 50)))
  (match (map-get? dst-incidents { year: year, timezone: timezone })
    incident-data (ok (some (get march-incidents incident-data)))
    (ok none)
  )
)

;; Get November incidents for year and timezone
(define-read-only (get-november-incidents (year uint) (timezone (string-ascii 50)))
  (match (map-get? dst-incidents { year: year, timezone: timezone })
    incident-data (ok (some (get november-incidents incident-data)))
    (ok none)
  )
)

;; private functions

;; Calculate panic coefficient based on incidents
;; Formula: (march * 2 + november * 2 + severity * 10) / total
(define-private (calculate-panic-coefficient (march uint) (november uint) (total uint) (severity uint))
  (let
    (
      (march-weight (* march u2))
      (november-weight (* november u2))
      (severity-weight (* severity u10))
      (numerator (+ (+ march-weight november-weight) severity-weight))
    )
    (if (> total u0)
      (/ (* numerator u100) total)
      u0
    )
  )
)

