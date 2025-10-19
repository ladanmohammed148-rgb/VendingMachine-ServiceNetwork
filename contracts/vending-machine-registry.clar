;; vending-machine-registry
;; Comprehensive vending machine catalog with product inventory, accessibility features, and payment system status

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-MACHINE-NOT-FOUND (err u101))
(define-constant ERR-INVALID-PARAMS (err u102))
(define-constant ERR-ALREADY-EXISTS (err u103))
(define-constant ERR-INVALID-PRICE (err u104))
(define-constant ERR-PRODUCT-NOT-FOUND (err u105))

;; Data Variables
(define-data-var next-machine-id uint u1)
(define-data-var next-product-id uint u1)
(define-data-var total-registered-machines uint u0)

;; Machine Registry Structure
(define-map machines
  { machine-id: uint }
  {
    owner: principal,
    location: (string-utf8 200),
    latitude: int,
    longitude: int,
    machine-type: (string-utf8 50),
    ada-compliant: bool,
    accessible-height: bool,
    braille-support: bool,
    audio-support: bool,
    wheelchair-accessible: bool,
    payment-cash: bool,
    payment-card: bool,
    payment-mobile: bool,
    payment-crypto: bool,
    status: (string-utf8 20),
    last-maintenance: uint,
    registration-time: uint,
    active: bool
  }
)

;; Product Catalog for each machine
(define-map machine-products
  { machine-id: uint, product-id: uint }
  {
    name: (string-utf8 100),
    category: (string-utf8 50),
    price: uint,
    stock-level: uint,
    max-capacity: uint,
    is-healthy: bool,
    calories: uint,
    nutritional-score: uint,
    expiry-date: uint,
    supplier: (string-utf8 100),
    active: bool
  }
)

;; Machine operator permissions
(define-map machine-operators
  { machine-id: uint }
  { operators: (list 10 principal) }
)

;; Accessibility compliance tracking
(define-map accessibility-reports
  { machine-id: uint, report-id: uint }
  {
    inspector: principal,
    compliance-score: uint,
    ada-height-check: bool,
    payment-accessibility: bool,
    visual-accessibility: bool,
    audio-accessibility: bool,
    report-date: uint,
    notes: (string-utf8 500)
  }
)

;; Health metrics tracking
(define-map health-metrics
  { machine-id: uint }
  {
    healthy-options-count: uint,
    total-products: uint,
    average-nutritional-score: uint,
    healthy-sales-ratio: uint,
    last-health-update: uint
  }
)

;; Public Functions

;; Register a new vending machine
(define-public (register-machine
    (location (string-utf8 200))
    (latitude int)
    (longitude int)
    (machine-type (string-utf8 50))
    (ada-compliant bool)
    (accessible-height bool)
    (braille-support bool)
    (audio-support bool)
    (wheelchair-accessible bool)
    (payment-cash bool)
    (payment-card bool)
    (payment-mobile bool)
    (payment-crypto bool)
  )
  (let
    (
      (machine-id (var-get next-machine-id))
    )
    (asserts! (> (len location) u0) ERR-INVALID-PARAMS)
    (asserts! (> (len machine-type) u0) ERR-INVALID-PARAMS)
    
    (map-set machines
      { machine-id: machine-id }
      {
        owner: tx-sender,
        location: location,
        latitude: latitude,
        longitude: longitude,
        machine-type: machine-type,
        ada-compliant: ada-compliant,
        accessible-height: accessible-height,
        braille-support: braille-support,
        audio-support: audio-support,
        wheelchair-accessible: wheelchair-accessible,
        payment-cash: payment-cash,
        payment-card: payment-card,
        payment-mobile: payment-mobile,
        payment-crypto: payment-crypto,
        status: u"active",
        last-maintenance: stacks-block-height,
        registration-time: stacks-block-height,
        active: true
      }
    )
    
    (map-set machine-operators
      { machine-id: machine-id }
      { operators: (list tx-sender) }
    )
    
    (var-set next-machine-id (+ machine-id u1))
    (var-set total-registered-machines (+ (var-get total-registered-machines) u1))
    
    (ok machine-id)
  )
)

;; Add product to machine inventory
(define-public (add-product-to-machine
    (machine-id uint)
    (name (string-utf8 100))
    (category (string-utf8 50))
    (price uint)
    (stock-level uint)
    (max-capacity uint)
    (is-healthy bool)
    (calories uint)
    (nutritional-score uint)
    (expiry-date uint)
    (supplier (string-utf8 100))
  )
  (let
    (
      (product-id (var-get next-product-id))
      (machine (unwrap! (map-get? machines { machine-id: machine-id }) ERR-MACHINE-NOT-FOUND))
    )
    (asserts! (is-authorized-operator machine-id tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (> price u0) ERR-INVALID-PRICE)
    (asserts! (> (len name) u0) ERR-INVALID-PARAMS)
    (asserts! (<= stock-level max-capacity) ERR-INVALID-PARAMS)
    
    (map-set machine-products
      { machine-id: machine-id, product-id: product-id }
      {
        name: name,
        category: category,
        price: price,
        stock-level: stock-level,
        max-capacity: max-capacity,
        is-healthy: is-healthy,
        calories: calories,
        nutritional-score: nutritional-score,
        expiry-date: expiry-date,
        supplier: supplier,
        active: true
      }
    )
    
    (var-set next-product-id (+ product-id u1))
    (unwrap-panic (update-health-metrics machine-id))
    
    (ok product-id)
  )
)

;; Update machine status
(define-public (update-machine-status (machine-id uint) (new-status (string-utf8 20)))
  (let
    (
      (machine (unwrap! (map-get? machines { machine-id: machine-id }) ERR-MACHINE-NOT-FOUND))
    )
    (asserts! (is-authorized-operator machine-id tx-sender) ERR-NOT-AUTHORIZED)
    
    (map-set machines
      { machine-id: machine-id }
      (merge machine { status: new-status })
    )
    
    (ok true)
  )
)

;; Update product stock level
(define-public (update-product-stock (machine-id uint) (product-id uint) (new-stock uint))
  (let
    (
      (product (unwrap! (map-get? machine-products { machine-id: machine-id, product-id: product-id }) ERR-PRODUCT-NOT-FOUND))
    )
    (asserts! (is-authorized-operator machine-id tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (<= new-stock (get max-capacity product)) ERR-INVALID-PARAMS)
    
    (map-set machine-products
      { machine-id: machine-id, product-id: product-id }
      (merge product { stock-level: new-stock })
    )
    
    (ok true)
  )
)

;; Record maintenance activity
(define-public (record-maintenance (machine-id uint))
  (let
    (
      (machine (unwrap! (map-get? machines { machine-id: machine-id }) ERR-MACHINE-NOT-FOUND))
    )
    (asserts! (is-authorized-operator machine-id tx-sender) ERR-NOT-AUTHORIZED)
    
    (map-set machines
      { machine-id: machine-id }
      (merge machine { last-maintenance: stacks-block-height })
    )
    
    (ok true)
  )
)

;; Add operator to machine
(define-public (add-machine-operator (machine-id uint) (new-operator principal))
  (let
    (
      (machine (unwrap! (map-get? machines { machine-id: machine-id }) ERR-MACHINE-NOT-FOUND))
      (current-operators (default-to { operators: (list) } (map-get? machine-operators { machine-id: machine-id })))
    )
    (asserts! (is-eq tx-sender (get owner machine)) ERR-NOT-AUTHORIZED)
    
    (map-set machine-operators
      { machine-id: machine-id }
      { operators: (unwrap! (as-max-len? (append (get operators current-operators) new-operator) u10) ERR-INVALID-PARAMS) }
    )
    
    (ok true)
  )
)

;; Private Functions

;; Check if user is authorized operator for machine
(define-private (is-authorized-operator (machine-id uint) (user principal))
  (let
    (
      (machine (unwrap! (map-get? machines { machine-id: machine-id }) false))
      (operators-data (map-get? machine-operators { machine-id: machine-id }))
    )
    (or
      (is-eq user (get owner machine))
      (match operators-data
        operators-info (is-some (index-of (get operators operators-info) user))
        false
      )
    )
  )
)

;; Update health metrics for a machine
(define-private (update-health-metrics (machine-id uint))
  (let
    (
      ;; This is a simplified version - in practice, you'd iterate through all products
      (healthy-count u1) ;; Placeholder
      (total-count u1) ;; Placeholder
    )
    (map-set health-metrics
      { machine-id: machine-id }
      {
        healthy-options-count: healthy-count,
        total-products: total-count,
        average-nutritional-score: u75, ;; Placeholder
        healthy-sales-ratio: u50, ;; Placeholder
        last-health-update: stacks-block-height
      }
    )
    (ok true)
  )
)

;; Read-Only Functions

;; Get machine details
(define-read-only (get-machine-info (machine-id uint))
  (map-get? machines { machine-id: machine-id })
)

;; Get product details
(define-read-only (get-product-info (machine-id uint) (product-id uint))
  (map-get? machine-products { machine-id: machine-id, product-id: product-id })
)

;; Get health metrics
(define-read-only (get-health-metrics (machine-id uint))
  (map-get? health-metrics { machine-id: machine-id })
)

;; Get total registered machines
(define-read-only (get-total-machines)
  (var-get total-registered-machines)
)

;; Get next machine ID
(define-read-only (get-next-machine-id)
  (var-get next-machine-id)
)

;; Check if machine exists
(define-read-only (machine-exists (machine-id uint))
  (is-some (map-get? machines { machine-id: machine-id }))
)

