;; inventory-tracking-monitor
;; Monitor stock levels, product freshness, and coordinate restocking schedules

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u200))
(define-constant ERR-MACHINE-NOT-FOUND (err u201))
(define-constant ERR-INVALID-PARAMS (err u202))
(define-constant ERR-PRODUCT-NOT-FOUND (err u203))
(define-constant ERR-INSUFFICIENT-STOCK (err u204))
(define-constant ERR-EXPIRED-PRODUCT (err u205))
(define-constant ERR-INVALID-QUANTITY (err u206))
(define-constant ERR-RESTOCKING-NOT-NEEDED (err u207))

;; Stock alert thresholds
(define-constant LOW-STOCK-THRESHOLD u10)
(define-constant CRITICAL-STOCK-THRESHOLD u3)
(define-constant EXPIRY-WARNING-DAYS u7)

;; Data Variables
(define-data-var next-alert-id uint u1)
(define-data-var next-restocking-id uint u1)
(define-data-var total-alerts uint u0)
(define-data-var total-restocking-orders uint u0)

;; Current inventory tracking
(define-map current-inventory
  { machine-id: uint, product-id: uint }
  {
    current-stock: uint,
    reserved-stock: uint,
    available-stock: uint,
    last-updated: uint,
    last-sale: uint,
    total-sales: uint,
    restocking-needed: bool,
    expiry-date: uint,
    batch-number: (string-utf8 50),
    supplier-id: (string-utf8 100)
  }
)

;; Stock alerts and notifications
(define-map stock-alerts
  { alert-id: uint }
  {
    machine-id: uint,
    product-id: uint,
    alert-type: (string-utf8 30),
    alert-message: (string-utf8 200),
    severity: (string-utf8 20),
    created-at: uint,
    acknowledged: bool,
    resolved: bool,
    resolver: (optional principal)
  }
)

;; Restocking orders and schedules
(define-map restocking-orders
  { order-id: uint }
  {
    machine-id: uint,
    product-id: uint,
    requested-quantity: uint,
    supplier: (string-utf8 100),
    order-status: (string-utf8 30),
    order-date: uint,
    expected-delivery: uint,
    actual-delivery: (optional uint),
    delivered-quantity: (optional uint),
    cost: uint,
    order-notes: (string-utf8 300)
  }
)

;; Machine performance metrics
(define-map machine-performance
  { machine-id: uint }
  {
    total-products: uint,
    products-in-stock: uint,
    products-out-of-stock: uint,
    products-low-stock: uint,
    products-expired: uint,
    last-restocking: uint,
    average-sales-per-day: uint,
    revenue-today: uint,
    revenue-total: uint
  }
)

;; Sales tracking for analytics
(define-map sales-records
  { machine-id: uint, product-id: uint, sale-id: uint }
  {
    quantity: uint,
    sale-price: uint,
    sale-time: uint,
    payment-method: (string-utf8 20),
    customer-type: (optional (string-utf8 30))
  }
)

;; Supplier information and performance
(define-map supplier-performance
  { supplier-id: (string-utf8 100) }
  {
    total-orders: uint,
    completed-orders: uint,
    average-delivery-time: uint,
    reliability-score: uint,
    last-delivery: uint,
    total-cost: uint
  }
)

;; Public Functions

;; Update inventory stock levels
(define-public (update-inventory
    (machine-id uint)
    (product-id uint)
    (new-stock uint)
    (reserved uint)
    (expiry-date uint)
    (batch-number (string-utf8 50))
    (supplier-id (string-utf8 100))
  )
  (let
    (
      (current-data (default-to 
        { current-stock: u0, reserved-stock: u0, available-stock: u0, last-updated: u0, 
          last-sale: u0, total-sales: u0, restocking-needed: false, expiry-date: u0, 
          batch-number: u"", supplier-id: u"" }
        (map-get? current-inventory { machine-id: machine-id, product-id: product-id })
      ))
      (available (- new-stock reserved))
    )
    ;; Authorization check would typically verify machine operator permissions
    (asserts! (>= new-stock reserved) ERR-INVALID-PARAMS)
    (asserts! (> expiry-date stacks-block-height) ERR-EXPIRED-PRODUCT)
    
    (map-set current-inventory
      { machine-id: machine-id, product-id: product-id }
      {
        current-stock: new-stock,
        reserved-stock: reserved,
        available-stock: available,
        last-updated: stacks-block-height,
        last-sale: (get last-sale current-data),
        total-sales: (get total-sales current-data),
        restocking-needed: (<= new-stock LOW-STOCK-THRESHOLD),
        expiry-date: expiry-date,
        batch-number: batch-number,
        supplier-id: supplier-id
      }
    )
    
    ;; Generate alerts if needed
    (unwrap-panic (check-and-create-alerts machine-id product-id new-stock expiry-date))
    (unwrap-panic (update-machine-performance machine-id))
    
    (ok true)
  )
)

;; Record a sale transaction
(define-public (record-sale
    (machine-id uint)
    (product-id uint)
    (quantity uint)
    (sale-price uint)
    (payment-method (string-utf8 20))
    (customer-type (optional (string-utf8 30)))
  )
  (let
    (
      (inventory (unwrap! (map-get? current-inventory { machine-id: machine-id, product-id: product-id }) ERR-PRODUCT-NOT-FOUND))
      (new-stock (- (get current-stock inventory) quantity))
      (sale-id (+ (get total-sales inventory) u1))
    )
    (asserts! (> quantity u0) ERR-INVALID-QUANTITY)
    (asserts! (>= (get available-stock inventory) quantity) ERR-INSUFFICIENT-STOCK)
    (asserts! (>= (get expiry-date inventory) stacks-block-height) ERR-EXPIRED-PRODUCT)
    
    ;; Update inventory
    (map-set current-inventory
      { machine-id: machine-id, product-id: product-id }
      (merge inventory {
        current-stock: new-stock,
        available-stock: (- (get available-stock inventory) quantity),
        last-sale: stacks-block-height,
        total-sales: sale-id
      })
    )
    
    ;; Record sale
    (map-set sales-records
      { machine-id: machine-id, product-id: product-id, sale-id: sale-id }
      {
        quantity: quantity,
        sale-price: sale-price,
        sale-time: stacks-block-height,
        payment-method: payment-method,
        customer-type: customer-type
      }
    )
    
    ;; Check for low stock alerts
    (unwrap-panic (check-and-create-alerts machine-id product-id new-stock (get expiry-date inventory)))
    (unwrap-panic (update-machine-performance machine-id))
    
    (ok sale-id)
  )
)

;; Create restocking order
(define-public (create-restocking-order
    (machine-id uint)
    (product-id uint)
    (quantity uint)
    (supplier (string-utf8 100))
    (expected-delivery uint)
    (cost uint)
    (notes (string-utf8 300))
  )
  (let
    (
      (order-id (var-get next-restocking-id))
      (inventory (unwrap! (map-get? current-inventory { machine-id: machine-id, product-id: product-id }) ERR-PRODUCT-NOT-FOUND))
    )
    (asserts! (> quantity u0) ERR-INVALID-QUANTITY)
    (asserts! (get restocking-needed inventory) ERR-RESTOCKING-NOT-NEEDED)
    (asserts! (> expected-delivery stacks-block-height) ERR-INVALID-PARAMS)
    
    (map-set restocking-orders
      { order-id: order-id }
      {
        machine-id: machine-id,
        product-id: product-id,
        requested-quantity: quantity,
        supplier: supplier,
        order-status: u"pending",
        order-date: stacks-block-height,
        expected-delivery: expected-delivery,
        actual-delivery: none,
        delivered-quantity: none,
        cost: cost,
        order-notes: notes
      }
    )
    
    (var-set next-restocking-id (+ order-id u1))
    (var-set total-restocking-orders (+ (var-get total-restocking-orders) u1))
    
    (ok order-id)
  )
)

;; Complete restocking order
(define-public (complete-restocking-order
    (order-id uint)
    (delivered-quantity uint)
  )
  (let
    (
      (order (unwrap! (map-get? restocking-orders { order-id: order-id }) ERR-PRODUCT-NOT-FOUND))
    )
    (asserts! (is-eq (get order-status order) u"pending") ERR-INVALID-PARAMS)
    (asserts! (> delivered-quantity u0) ERR-INVALID-QUANTITY)
    
    (map-set restocking-orders
      { order-id: order-id }
      (merge order {
        order-status: u"completed",
        actual-delivery: (some stacks-block-height),
        delivered-quantity: (some delivered-quantity)
      })
    )
    
    ;; Update inventory with new stock
    (let
      (
        (inventory (unwrap! (map-get? current-inventory 
          { machine-id: (get machine-id order), product-id: (get product-id order) }) ERR-PRODUCT-NOT-FOUND))
        (new-total-stock (+ (get current-stock inventory) delivered-quantity))
      )
      (map-set current-inventory
        { machine-id: (get machine-id order), product-id: (get product-id order) }
        (merge inventory {
          current-stock: new-total-stock,
          available-stock: (+ (get available-stock inventory) delivered-quantity),
          restocking-needed: (<= new-total-stock LOW-STOCK-THRESHOLD),
          last-updated: stacks-block-height
        })
      )
    )
    
    (unwrap-panic (update-supplier-performance (get supplier order)))
    
    (ok true)
  )
)

;; Acknowledge alert
(define-public (acknowledge-alert (alert-id uint))
  (let
    (
      (alert (unwrap! (map-get? stock-alerts { alert-id: alert-id }) ERR-PRODUCT-NOT-FOUND))
    )
    (asserts! (not (get acknowledged alert)) ERR-INVALID-PARAMS)
    
    (map-set stock-alerts
      { alert-id: alert-id }
      (merge alert { acknowledged: true })
    )
    
    (ok true)
  )
)

;; Private Functions

;; Check stock levels and create alerts if needed
(define-private (check-and-create-alerts (machine-id uint) (product-id uint) (stock-level uint) (expiry-date uint))
  (begin
    ;; Check for low stock
    (if (<= stock-level CRITICAL-STOCK-THRESHOLD)
      (unwrap-panic (create-alert machine-id product-id u"critical-stock" u"Critical stock level reached" u"high"))
      (if (<= stock-level LOW-STOCK-THRESHOLD)
        (unwrap-panic (create-alert machine-id product-id u"low-stock" u"Low stock level detected" u"medium"))
        u0
      )
    )
    
    ;; Check for expiry warning
    (if (<= (- expiry-date stacks-block-height) EXPIRY-WARNING-DAYS)
      (unwrap-panic (create-alert machine-id product-id u"expiry-warning" u"Product approaching expiry date" u"medium"))
      u0
    )
    (ok true)
  )
)

;; Create a new alert
(define-private (create-alert (machine-id uint) (product-id uint) (alert-type (string-utf8 30)) (message (string-utf8 200)) (severity (string-utf8 20)))
  (let
    (
      (alert-id (var-get next-alert-id))
    )
    (map-set stock-alerts
      { alert-id: alert-id }
      {
        machine-id: machine-id,
        product-id: product-id,
        alert-type: alert-type,
        alert-message: message,
        severity: severity,
        created-at: stacks-block-height,
        acknowledged: false,
        resolved: false,
        resolver: none
      }
    )
    
    (var-set next-alert-id (+ alert-id u1))
    (var-set total-alerts (+ (var-get total-alerts) u1))
    
    (ok alert-id)
  )
)

;; Update machine performance metrics
(define-private (update-machine-performance (machine-id uint))
  (let
    (
      ;; Simplified calculation - in practice would aggregate all products for the machine
      (current-metrics (default-to 
        { total-products: u0, products-in-stock: u0, products-out-of-stock: u0, 
          products-low-stock: u0, products-expired: u0, last-restocking: u0, 
          average-sales-per-day: u0, revenue-today: u0, revenue-total: u0 }
        (map-get? machine-performance { machine-id: machine-id })
      ))
    )
    (map-set machine-performance
      { machine-id: machine-id }
      (merge current-metrics {
        last-restocking: stacks-block-height,
        revenue-today: (+ (get revenue-today current-metrics) u100) ;; Simplified
      })
    )
    (ok true)
  )
)

;; Update supplier performance metrics
(define-private (update-supplier-performance (supplier-id (string-utf8 100)))
  (let
    (
      (current-data (default-to 
        { total-orders: u0, completed-orders: u0, average-delivery-time: u0, 
          reliability-score: u100, last-delivery: u0, total-cost: u0 }
        (map-get? supplier-performance { supplier-id: supplier-id })
      ))
    )
    (map-set supplier-performance
      { supplier-id: supplier-id }
      (merge current-data {
        completed-orders: (+ (get completed-orders current-data) u1),
        last-delivery: stacks-block-height
      })
    )
    (ok true)
  )
)

;; Read-Only Functions

;; Get current inventory for a product
(define-read-only (get-inventory (machine-id uint) (product-id uint))
  (map-get? current-inventory { machine-id: machine-id, product-id: product-id })
)

;; Get stock alert details
(define-read-only (get-alert (alert-id uint))
  (map-get? stock-alerts { alert-id: alert-id })
)

;; Get restocking order details
(define-read-only (get-restocking-order (order-id uint))
  (map-get? restocking-orders { order-id: order-id })
)

;; Get machine performance metrics
(define-read-only (get-machine-performance (machine-id uint))
  (map-get? machine-performance { machine-id: machine-id })
)

;; Get supplier performance
(define-read-only (get-supplier-performance (supplier-id (string-utf8 100)))
  (map-get? supplier-performance { supplier-id: supplier-id })
)

;; Get total alerts count
(define-read-only (get-total-alerts)
  (var-get total-alerts)
)

;; Get total restocking orders
(define-read-only (get-total-restocking-orders)
  (var-get total-restocking-orders)
)

