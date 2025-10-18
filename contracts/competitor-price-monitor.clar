;; Competitor Price Monitor Contract
;; Monitors competitor pricing and market intelligence,
;; tracks price changes, analyzes pricing strategies, and identifies opportunities

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_INVALID_PRICE (err u101))
(define-constant ERR_PRODUCT_NOT_FOUND (err u102))
(define-constant ERR_COMPETITOR_EXISTS (err u103))
(define-constant ERR_COMPETITOR_NOT_FOUND (err u104))
(define-constant MIN_PRICE u1)
(define-constant MAX_PRICE u1000000000)

;; Data Variables
(define-data-var next-product-id uint u1)
(define-data-var next-competitor-id uint u1)
(define-data-var total-price-records uint u0)
(define-data-var contract-active bool true)

;; Data Maps
(define-map products
  { product-id: uint }
  {
    name: (string-ascii 64),
    category: (string-ascii 32),
    sku: (string-ascii 32),
    created-by: principal,
    created-at: uint,
    active: bool
  }
)

(define-map competitors
  { competitor-id: uint }
  {
    name: (string-ascii 64),
    domain: (string-ascii 128),
    region: (string-ascii 32),
    added-by: principal,
    added-at: uint,
    active: bool,
    reliability-score: uint
  }
)

(define-map price-records
  { product-id: uint, competitor-id: uint, timestamp: uint }
  {
    price: uint,
    currency: (string-ascii 3),
    in-stock: bool,
    discount-percentage: uint,
    recorded-by: principal,
    verified: bool,
    source-url: (string-ascii 256)
  }
)

(define-map price-analytics
  { product-id: uint }
  {
    min-price: uint,
    max-price: uint,
    avg-price: uint,
    median-price: uint,
    price-trend: (string-ascii 16),
    volatility-score: uint,
    last-updated: uint,
    record-count: uint
  }
)

(define-map user-permissions
  { user: principal }
  {
    can-add-products: bool,
    can-add-competitors: bool,
    can-record-prices: bool,
    can-verify-prices: bool,
    role: (string-ascii 16)
  }
)

;; Private Functions
(define-private (is-authorized (action (string-ascii 16)))
  (or 
    (is-eq tx-sender CONTRACT_OWNER)
    (match (map-get? user-permissions { user: tx-sender })
      permission (and
        (if (is-eq action "add-product") (get can-add-products permission) true)
        (if (is-eq action "add-competitor") (get can-add-competitors permission) true)
        (if (is-eq action "record-price") (get can-record-prices permission) true)
        (if (is-eq action "verify-price") (get can-verify-prices permission) true)
      )
      false
    )
  )
)

(define-private (validate-price (price uint))
  (and (>= price MIN_PRICE) (<= price MAX_PRICE))
)

(define-private (calculate-discount-percentage (original-price uint) (sale-price uint))
  (if (> original-price sale-price)
    (/ (* (- original-price sale-price) u100) original-price)
    u0
  )
)

(define-private (min-uint (a uint) (b uint))
  (if (<= a b) a b)
)

(define-private (max-uint (a uint) (b uint))
  (if (>= a b) a b)
)

(define-private (update-price-analytics (product-id uint) (new-price uint))
  (let (
    (current-analytics (default-to 
      { min-price: new-price, max-price: new-price, avg-price: new-price, 
        median-price: new-price, price-trend: "stable", volatility-score: u0,
        last-updated: block-height, record-count: u0 }
      (map-get? price-analytics { product-id: product-id })
    ))
    (new-record-count (+ (get record-count current-analytics) u1))
    (new-min (min-uint (get min-price current-analytics) new-price))
    (new-max (max-uint (get max-price current-analytics) new-price))
  )
    (map-set price-analytics { product-id: product-id }
      {
        min-price: new-min,
        max-price: new-max,
        avg-price: (/ (+ (* (get avg-price current-analytics) (get record-count current-analytics)) new-price) new-record-count),
        median-price: (/ (+ new-min new-max) u2),
        price-trend: (if (> new-price (get avg-price current-analytics)) "increasing" "decreasing"),
        volatility-score: (if (> new-record-count u1) (/ (* (- new-max new-min) u100) (get avg-price current-analytics)) u0),
        last-updated: block-height,
        record-count: new-record-count
      }
    )
  )
)

;; Public Functions
(define-public (add-product (name (string-ascii 64)) (category (string-ascii 32)) (sku (string-ascii 32)))
  (let (
    (product-id (var-get next-product-id))
  )
    (asserts! (is-authorized "add-product") ERR_UNAUTHORIZED)
    (asserts! (var-get contract-active) (err u999))
    (map-set products { product-id: product-id }
      {
        name: name,
        category: category,
        sku: sku,
        created-by: tx-sender,
        created-at: block-height,
        active: true
      }
    )
    (var-set next-product-id (+ product-id u1))
    (ok product-id)
  )
)

(define-public (add-competitor (name (string-ascii 64)) (domain (string-ascii 128)) (region (string-ascii 32)))
  (let (
    (competitor-id (var-get next-competitor-id))
  )
    (asserts! (is-authorized "add-competitor") ERR_UNAUTHORIZED)
    (asserts! (var-get contract-active) (err u999))
    (map-set competitors { competitor-id: competitor-id }
      {
        name: name,
        domain: domain,
        region: region,
        added-by: tx-sender,
        added-at: block-height,
        active: true,
        reliability-score: u100
      }
    )
    (var-set next-competitor-id (+ competitor-id u1))
    (ok competitor-id)
  )
)

(define-public (record-price (product-id uint) (competitor-id uint) (price uint) 
                           (currency (string-ascii 3)) (in-stock bool) 
                           (source-url (string-ascii 256)))
  (let (
    (timestamp block-height)
  )
    (asserts! (is-authorized "record-price") ERR_UNAUTHORIZED)
    (asserts! (validate-price price) ERR_INVALID_PRICE)
    (asserts! (var-get contract-active) (err u999))
    (asserts! (is-some (map-get? products { product-id: product-id })) ERR_PRODUCT_NOT_FOUND)
    (asserts! (is-some (map-get? competitors { competitor-id: competitor-id })) ERR_COMPETITOR_NOT_FOUND)
    
    (map-set price-records 
      { product-id: product-id, competitor-id: competitor-id, timestamp: timestamp }
      {
        price: price,
        currency: currency,
        in-stock: in-stock,
        discount-percentage: u0,
        recorded-by: tx-sender,
        verified: false,
        source-url: source-url
      }
    )
    (update-price-analytics product-id price)
    (var-set total-price-records (+ (var-get total-price-records) u1))
    (ok true)
  )
)

(define-public (verify-price-record (product-id uint) (competitor-id uint) (timestamp uint))
  (let (
    (record (unwrap! (map-get? price-records { product-id: product-id, competitor-id: competitor-id, timestamp: timestamp }) ERR_PRODUCT_NOT_FOUND))
  )
    (asserts! (is-authorized "verify-price") ERR_UNAUTHORIZED)
    (map-set price-records 
      { product-id: product-id, competitor-id: competitor-id, timestamp: timestamp }
      (merge record { verified: true })
    )
    (ok true)
  )
)

(define-public (grant-permissions (user principal) (can-add-products bool) (can-add-competitors bool) 
                                 (can-record-prices bool) (can-verify-prices bool) (role (string-ascii 16)))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (map-set user-permissions { user: user }
      {
        can-add-products: can-add-products,
        can-add-competitors: can-add-competitors,
        can-record-prices: can-record-prices,
        can-verify-prices: can-verify-prices,
        role: role
      }
    )
    (ok true)
  )
)

;; Read-only Functions
(define-read-only (get-product (product-id uint))
  (map-get? products { product-id: product-id })
)

(define-read-only (get-competitor (competitor-id uint))
  (map-get? competitors { competitor-id: competitor-id })
)

(define-read-only (get-price-record (product-id uint) (competitor-id uint) (timestamp uint))
  (map-get? price-records { product-id: product-id, competitor-id: competitor-id, timestamp: timestamp })
)

(define-read-only (get-price-analytics (product-id uint))
  (map-get? price-analytics { product-id: product-id })
)

(define-read-only (get-user-permissions (user principal))
  (map-get? user-permissions { user: user })
)

(define-read-only (get-contract-stats)
  {
    total-products: (var-get next-product-id),
    total-competitors: (var-get next-competitor-id),
    total-price-records: (var-get total-price-records),
    contract-active: (var-get contract-active),
    contract-owner: CONTRACT_OWNER
  }
)
