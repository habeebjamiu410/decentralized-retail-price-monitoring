;; Dynamic Pricing Engine Contract
;; Executes dynamic pricing strategies and promotional campaigns,
;; adjusts prices based on market conditions, and optimizes profit margins

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u200))
(define-constant ERR_INVALID_STRATEGY (err u201))
(define-constant ERR_CAMPAIGN_NOT_FOUND (err u202))
(define-constant ERR_CAMPAIGN_ACTIVE (err u203))
(define-constant ERR_INVALID_DISCOUNT (err u204))
(define-constant ERR_INSUFFICIENT_MARGIN (err u205))
(define-constant MIN_MARGIN_PERCENT u5)
(define-constant MAX_DISCOUNT_PERCENT u80)

;; Data Variables
(define-data-var next-strategy-id uint u1)
(define-data-var next-campaign-id uint u1)
(define-data-var total-campaigns uint u0)
(define-data-var engine-active bool true)
(define-data-var global-margin-target uint u20)

;; Data Maps
(define-map pricing-strategies
  { strategy-id: uint }
  {
    name: (string-ascii 64),
    strategy-type: (string-ascii 32),
    base-markup-percent: uint,
    competitor-factor: uint,
    demand-factor: uint,
    inventory-factor: uint,
    created-by: principal,
    created-at: uint,
    active: bool
  }
)

(define-map promotional-campaigns
  { campaign-id: uint }
  {
    name: (string-ascii 64),
    campaign-type: (string-ascii 32),
    discount-percentage: uint,
    start-block: uint,
    end-block: uint,
    target-products: (list 20 uint),
    max-usage: uint,
    current-usage: uint,
    created-by: principal,
    active: bool,
    budget-limit: uint,
    spent-amount: uint
  }
)

(define-map dynamic-prices
  { product-id: uint }
  {
    base-price: uint,
    current-price: uint,
    cost-price: uint,
    strategy-id: uint,
    last-updated: uint,
    competitor-avg-price: uint,
    demand-score: uint,
    inventory-level: uint,
    margin-percentage: uint
  }
)

(define-map campaign-analytics
  { campaign-id: uint }
  {
    total-revenue: uint,
    total-orders: uint,
    avg-order-value: uint,
    conversion-rate: uint,
    roi-percentage: uint,
    customer-reach: uint,
    performance-score: uint,
    last-calculated: uint
  }
)

(define-map market-conditions
  { condition-type: (string-ascii 32) }
  {
    current-value: uint,
    trend: (string-ascii 16),
    impact-factor: uint,
    last-updated: uint,
    confidence-level: uint
  }
)

(define-map user-roles
  { user: principal }
  {
    can-create-strategies: bool,
    can-manage-campaigns: bool,
    can-set-prices: bool,
    can-view-analytics: bool,
    role-level: uint
  }
)

;; Private Functions
(define-private (max-uint (a uint) (b uint))
  (if (>= a b) a b)
)

(define-private (is-authorized (action (string-ascii 32)))
  (or 
    (is-eq tx-sender CONTRACT_OWNER)
    (match (map-get? user-roles { user: tx-sender })
      role (and
        (if (is-eq action "create-strategy") (get can-create-strategies role) true)
        (if (is-eq action "manage-campaign") (get can-manage-campaigns role) true)
        (if (is-eq action "set-price") (get can-set-prices role) true)
        (if (is-eq action "view-analytics") (get can-view-analytics role) true)
      )
      false
    )
  )
)

(define-private (calculate-dynamic-price (base-price uint) (strategy-id uint) 
                                       (competitor-avg uint) (demand-score uint) 
                                       (inventory-level uint))
  (let (
    (strategy (unwrap-panic (map-get? pricing-strategies { strategy-id: strategy-id })))
    (base-markup (get base-markup-percent strategy))
    (competitor-factor (get competitor-factor strategy))
    (demand-factor (get demand-factor strategy))
    (inventory-factor (get inventory-factor strategy))
    
    ;; Calculate price adjustments
    (competitor-adjustment (/ (* competitor-avg competitor-factor) u100))
    (demand-adjustment (/ (* base-price demand-score demand-factor) u10000))
    (inventory-adjustment (if (< inventory-level u50) 
                           (/ (* base-price inventory-factor) u100) 
                           u0))
    
    ;; Calculate final price
    (markup-price (+ base-price (/ (* base-price base-markup) u100)))
    (adjusted-price (+ markup-price competitor-adjustment demand-adjustment inventory-adjustment))
  )
    (max-uint adjusted-price (/ (* base-price u105) u100)) ;; Ensure minimum 5% margin
  )
)

(define-private (validate-campaign-budget (campaign-id uint) (additional-cost uint))
  (match (map-get? promotional-campaigns { campaign-id: campaign-id })
    campaign (< (+ (get spent-amount campaign) additional-cost) (get budget-limit campaign))
    false
  )
)

(define-private (update-campaign-usage (campaign-id uint) (cost uint))
  (match (map-get? promotional-campaigns { campaign-id: campaign-id })
    campaign 
      (map-set promotional-campaigns { campaign-id: campaign-id }
        (merge campaign {
          current-usage: (+ (get current-usage campaign) u1),
          spent-amount: (+ (get spent-amount campaign) cost)
        })
      )
    false
  )
)

(define-private (calculate-margin-percentage (selling-price uint) (cost-price uint))
  (if (> selling-price cost-price)
    (/ (* (- selling-price cost-price) u100) selling-price)
    u0
  )
)

;; Public Functions
(define-public (create-pricing-strategy (name (string-ascii 64)) (strategy-type (string-ascii 32))
                                       (base-markup-percent uint) (competitor-factor uint)
                                       (demand-factor uint) (inventory-factor uint))
  (let (
    (strategy-id (var-get next-strategy-id))
  )
    (asserts! (is-authorized "create-strategy") ERR_UNAUTHORIZED)
    (asserts! (var-get engine-active) (err u999))
    (asserts! (<= base-markup-percent u200) ERR_INVALID_STRATEGY)
    
    (map-set pricing-strategies { strategy-id: strategy-id }
      {
        name: name,
        strategy-type: strategy-type,
        base-markup-percent: base-markup-percent,
        competitor-factor: competitor-factor,
        demand-factor: demand-factor,
        inventory-factor: inventory-factor,
        created-by: tx-sender,
        created-at: block-height,
        active: true
      }
    )
    (var-set next-strategy-id (+ strategy-id u1))
    (ok strategy-id)
  )
)

(define-public (create-promotional-campaign (name (string-ascii 64)) (campaign-type (string-ascii 32))
                                           (discount-percentage uint) (duration-blocks uint)
                                           (target-products (list 20 uint)) (max-usage uint)
                                           (budget-limit uint))
  (let (
    (campaign-id (var-get next-campaign-id))
    (start-block block-height)
    (end-block (+ start-block duration-blocks))
  )
    (asserts! (is-authorized "manage-campaign") ERR_UNAUTHORIZED)
    (asserts! (<= discount-percentage MAX_DISCOUNT_PERCENT) ERR_INVALID_DISCOUNT)
    (asserts! (var-get engine-active) (err u999))
    
    (map-set promotional-campaigns { campaign-id: campaign-id }
      {
        name: name,
        campaign-type: campaign-type,
        discount-percentage: discount-percentage,
        start-block: start-block,
        end-block: end-block,
        target-products: target-products,
        max-usage: max-usage,
        current-usage: u0,
        created-by: tx-sender,
        active: true,
        budget-limit: budget-limit,
        spent-amount: u0
      }
    )
    
    (map-set campaign-analytics { campaign-id: campaign-id }
      {
        total-revenue: u0,
        total-orders: u0,
        avg-order-value: u0,
        conversion-rate: u0,
        roi-percentage: u0,
        customer-reach: u0,
        performance-score: u0,
        last-calculated: block-height
      }
    )
    
    (var-set next-campaign-id (+ campaign-id u1))
    (var-set total-campaigns (+ (var-get total-campaigns) u1))
    (ok campaign-id)
  )
)

(define-public (set-dynamic-price (product-id uint) (base-price uint) (cost-price uint)
                                 (strategy-id uint) (competitor-avg-price uint)
                                 (demand-score uint) (inventory-level uint))
  (let (
    (calculated-price (calculate-dynamic-price base-price strategy-id competitor-avg-price demand-score inventory-level))
    (margin-pct (calculate-margin-percentage calculated-price cost-price))
  )
    (asserts! (is-authorized "set-price") ERR_UNAUTHORIZED)
    (asserts! (>= margin-pct MIN_MARGIN_PERCENT) ERR_INSUFFICIENT_MARGIN)
    (asserts! (is-some (map-get? pricing-strategies { strategy-id: strategy-id })) ERR_INVALID_STRATEGY)
    
    (map-set dynamic-prices { product-id: product-id }
      {
        base-price: base-price,
        current-price: calculated-price,
        cost-price: cost-price,
        strategy-id: strategy-id,
        last-updated: block-height,
        competitor-avg-price: competitor-avg-price,
        demand-score: demand-score,
        inventory-level: inventory-level,
        margin-percentage: margin-pct
      }
    )
    (ok calculated-price)
  )
)

(define-public (apply-campaign-discount (product-id uint) (campaign-id uint) (order-value uint))
  (let (
    (campaign (unwrap! (map-get? promotional-campaigns { campaign-id: campaign-id }) ERR_CAMPAIGN_NOT_FOUND))
    (price-info (unwrap! (map-get? dynamic-prices { product-id: product-id }) (err u404)))
    (discount-amount (/ (* (get current-price price-info) (get discount-percentage campaign)) u100))
    (final-price (- (get current-price price-info) discount-amount))
  )
    (asserts! (get active campaign) (err u400))
    (asserts! (>= block-height (get start-block campaign)) (err u401))
    (asserts! (<= block-height (get end-block campaign)) (err u402))
    (asserts! (< (get current-usage campaign) (get max-usage campaign)) (err u403))
    (asserts! (validate-campaign-budget campaign-id discount-amount) (err u405))
    
    ;; Update campaign usage
    (update-campaign-usage campaign-id discount-amount)
    
    ;; Update price with discount
    (map-set dynamic-prices { product-id: product-id }
      (merge price-info { current-price: final-price, last-updated: block-height })
    )
    
    (ok { original-price: (get current-price price-info), discounted-price: final-price, savings: discount-amount })
  )
)

(define-public (update-market-condition (condition-type (string-ascii 32)) (value uint) 
                                       (trend (string-ascii 16)) (impact-factor uint)
                                       (confidence-level uint))
  (begin
    (asserts! (is-authorized "set-price") ERR_UNAUTHORIZED)
    (map-set market-conditions { condition-type: condition-type }
      {
        current-value: value,
        trend: trend,
        impact-factor: impact-factor,
        last-updated: block-height,
        confidence-level: confidence-level
      }
    )
    (ok true)
  )
)

(define-public (grant-user-role (user principal) (can-create-strategies bool) (can-manage-campaigns bool)
                               (can-set-prices bool) (can-view-analytics bool) (role-level uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (map-set user-roles { user: user }
      {
        can-create-strategies: can-create-strategies,
        can-manage-campaigns: can-manage-campaigns,
        can-set-prices: can-set-prices,
        can-view-analytics: can-view-analytics,
        role-level: role-level
      }
    )
    (ok true)
  )
)

;; Read-only Functions
(define-read-only (get-pricing-strategy (strategy-id uint))
  (map-get? pricing-strategies { strategy-id: strategy-id })
)

(define-read-only (get-promotional-campaign (campaign-id uint))
  (map-get? promotional-campaigns { campaign-id: campaign-id })
)

(define-read-only (get-dynamic-price (product-id uint))
  (map-get? dynamic-prices { product-id: product-id })
)

(define-read-only (get-campaign-analytics (campaign-id uint))
  (map-get? campaign-analytics { campaign-id: campaign-id })
)

(define-read-only (get-market-condition (condition-type (string-ascii 32)))
  (map-get? market-conditions { condition-type: condition-type })
)

(define-read-only (get-user-role (user principal))
  (map-get? user-roles { user: user })
)

(define-read-only (get-engine-stats)
  {
    total-strategies: (var-get next-strategy-id),
    total-campaigns: (var-get total-campaigns),
    active-campaigns: (var-get next-campaign-id),
    engine-active: (var-get engine-active),
    margin-target: (var-get global-margin-target),
    contract-owner: CONTRACT_OWNER
  }
)

(define-read-only (calculate-roi (campaign-id uint) (total-revenue uint) (total-cost uint))
  (if (> total-cost u0)
    (/ (* (- total-revenue total-cost) u100) total-cost)
    u0
  )
)
