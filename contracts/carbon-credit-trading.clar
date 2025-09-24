;; Carbon Credit Trading Contract
;; Verify carbon credits, facilitate trading, and ensure transparent price discovery

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_NOT_FOUND (err u101))
(define-constant ERR_INVALID_AMOUNT (err u102))
(define-constant ERR_INSUFFICIENT_BALANCE (err u103))
(define-constant ERR_INVALID_PRICE (err u104))
(define-constant ERR_ORDER_NOT_ACTIVE (err u105))
(define-constant ERR_SELF_TRADE (err u106))
(define-constant ERR_INVALID_CREDIT (err u107))
(define-constant ERR_ALREADY_EXISTS (err u108))

;; Data Variables
(define-data-var next-credit-id uint u1)
(define-data-var next-order-id uint u1)
(define-data-var trading-fee uint u25) ;; 0.25% fee (25/10000)
(define-data-var contract-balance uint u0)
(define-data-var total-volume uint u0)
(define-data-var admin principal CONTRACT_OWNER)

;; Data Maps
(define-map carbon-credits
  { credit-id: uint }
  {
    issuer: principal,
    project-name: (string-ascii 100),
    credit-type: (string-ascii 50),
    total-amount: uint,
    available-amount: uint,
    vintage-year: uint,
    verification-standard: (string-ascii 50),
    price-per-ton: uint,
    is-verified: bool,
    created-at: uint
  }
)

(define-map user-balances
  { user: principal, credit-id: uint }
  { balance: uint }
)

(define-map buy-orders
  { order-id: uint }
  {
    buyer: principal,
    credit-id: uint,
    amount: uint,
    price-per-ton: uint,
    is-active: bool,
    created-at: uint
  }
)

(define-map sell-orders
  { order-id: uint }
  {
    seller: principal,
    credit-id: uint,
    amount: uint,
    price-per-ton: uint,
    is-active: bool,
    created-at: uint
  }
)

(define-map trade-history
  { trade-id: uint }
  {
    buyer: principal,
    seller: principal,
    credit-id: uint,
    amount: uint,
    price-per-ton: uint,
    total-price: uint,
    fee: uint,
    timestamp: uint
  }
)

(define-map user-stats
  { user: principal }
  {
    total-bought: uint,
    total-sold: uint,
    total-trades: uint,
    reputation-score: uint
  }
)

;; Private Functions

(define-private (get-user-balance (user principal) (credit-id uint))
  (default-to u0 (get balance (map-get? user-balances { user: user, credit-id: credit-id })))
)

(define-private (update-user-balance (user principal) (credit-id uint) (new-balance uint))
  (map-set user-balances
    { user: user, credit-id: credit-id }
    { balance: new-balance }
  )
)

(define-private (calculate-fee (amount uint))
  (/ (* amount (var-get trading-fee)) u10000)
)

(define-private (update-user-stats (user principal) (amount uint) (is-buyer bool))
  (let (
    (current-stats (default-to 
      { total-bought: u0, total-sold: u0, total-trades: u0, reputation-score: u100 }
      (map-get? user-stats { user: user })
    ))
  )
    (map-set user-stats
      { user: user }
      {
        total-bought: (if is-buyer (+ (get total-bought current-stats) amount) (get total-bought current-stats)),
        total-sold: (if (not is-buyer) (+ (get total-sold current-stats) amount) (get total-sold current-stats)),
        total-trades: (+ (get total-trades current-stats) u1),
        reputation-score: (if (<= (+ (get reputation-score current-stats) u1) u1000) (+ (get reputation-score current-stats) u1) u1000)
      }
    )
  )
)

(define-private (execute-trade (buyer principal) (seller principal) (credit-id uint) (amount uint) (price uint))
  (let (
    (total-cost (* amount price))
    (fee (calculate-fee total-cost))
    (net-amount (- total-cost fee))
    (buyer-balance (get-user-balance buyer credit-id))
    (seller-balance (get-user-balance seller credit-id))
    (trade-id (var-get next-order-id))
  )
    ;; Transfer credits from seller to buyer
    (update-user-balance seller credit-id (- seller-balance amount))
    (update-user-balance buyer credit-id (+ buyer-balance amount))
    
    ;; Update contract balance with fee
    (var-set contract-balance (+ (var-get contract-balance) fee))
    
    ;; Update total volume
    (var-set total-volume (+ (var-get total-volume) total-cost))
    
    ;; Update user statistics
    (update-user-stats buyer amount true)
    (update-user-stats seller amount false)
    
    ;; Record trade history
    (map-set trade-history
      { trade-id: trade-id }
      {
        buyer: buyer,
        seller: seller,
        credit-id: credit-id,
        amount: amount,
        price-per-ton: price,
        total-price: total-cost,
        fee: fee,
        timestamp: block-height
      }
    )
    
    ;; Increment trade ID
    (var-set next-order-id (+ trade-id u1))
    (ok trade-id)
  )
)

;; Public Functions

;; Register new carbon credits
(define-public (register-carbon-credit 
  (project-name (string-ascii 100))
  (credit-type (string-ascii 50))
  (total-amount uint)
  (vintage-year uint)
  (verification-standard (string-ascii 50))
  (price-per-ton uint)
)
  (let (
    (credit-id (var-get next-credit-id))
  )
    (asserts! (> total-amount u0) ERR_INVALID_AMOUNT)
    (asserts! (> price-per-ton u0) ERR_INVALID_PRICE)
    (asserts! (>= vintage-year u2000) ERR_INVALID_CREDIT)
    
    ;; Create credit entry
    (map-set carbon-credits
      { credit-id: credit-id }
      {
        issuer: tx-sender,
        project-name: project-name,
        credit-type: credit-type,
        total-amount: total-amount,
        available-amount: total-amount,
        vintage-year: vintage-year,
        verification-standard: verification-standard,
        price-per-ton: price-per-ton,
        is-verified: false,
        created-at: block-height
      }
    )
    
    ;; Set issuer balance
    (update-user-balance tx-sender credit-id total-amount)
    
    ;; Increment credit ID
    (var-set next-credit-id (+ credit-id u1))
    (ok credit-id)
  )
)

;; Verify carbon credits (admin only)
(define-public (verify-carbon-credit (credit-id uint))
  (let (
    (credit (unwrap! (map-get? carbon-credits { credit-id: credit-id }) ERR_NOT_FOUND))
  )
    (asserts! (is-eq tx-sender (var-get admin)) ERR_UNAUTHORIZED)
    
    (map-set carbon-credits
      { credit-id: credit-id }
      (merge credit { is-verified: true })
    )
    (ok true)
  )
)

;; Create buy order
(define-public (create-buy-order (credit-id uint) (amount uint) (price-per-ton uint))
  (let (
    (order-id (var-get next-order-id))
    (credit (unwrap! (map-get? carbon-credits { credit-id: credit-id }) ERR_NOT_FOUND))
  )
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    (asserts! (> price-per-ton u0) ERR_INVALID_PRICE)
    (asserts! (get is-verified credit) ERR_INVALID_CREDIT)
    
    (map-set buy-orders
      { order-id: order-id }
      {
        buyer: tx-sender,
        credit-id: credit-id,
        amount: amount,
        price-per-ton: price-per-ton,
        is-active: true,
        created-at: block-height
      }
    )
    
    (var-set next-order-id (+ order-id u1))
    (ok order-id)
  )
)

;; Create sell order
(define-public (create-sell-order (credit-id uint) (amount uint) (price-per-ton uint))
  (let (
    (order-id (var-get next-order-id))
    (credit (unwrap! (map-get? carbon-credits { credit-id: credit-id }) ERR_NOT_FOUND))
    (user-balance (get-user-balance tx-sender credit-id))
  )
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    (asserts! (> price-per-ton u0) ERR_INVALID_PRICE)
    (asserts! (get is-verified credit) ERR_INVALID_CREDIT)
    (asserts! (>= user-balance amount) ERR_INSUFFICIENT_BALANCE)
    
    (map-set sell-orders
      { order-id: order-id }
      {
        seller: tx-sender,
        credit-id: credit-id,
        amount: amount,
        price-per-ton: price-per-ton,
        is-active: true,
        created-at: block-height
      }
    )
    
    (var-set next-order-id (+ order-id u1))
    (ok order-id)
  )
)

;; Execute trade between buy and sell orders
(define-public (execute-order-trade (buy-order-id uint) (sell-order-id uint))
  (let (
    (buy-order (unwrap! (map-get? buy-orders { order-id: buy-order-id }) ERR_NOT_FOUND))
    (sell-order (unwrap! (map-get? sell-orders { order-id: sell-order-id }) ERR_NOT_FOUND))
    (buyer (get buyer buy-order))
    (seller (get seller sell-order))
    (trade-amount (if (<= (get amount buy-order) (get amount sell-order)) (get amount buy-order) (get amount sell-order)))
  )
    (asserts! (get is-active buy-order) ERR_ORDER_NOT_ACTIVE)
    (asserts! (get is-active sell-order) ERR_ORDER_NOT_ACTIVE)
    (asserts! (is-eq (get credit-id buy-order) (get credit-id sell-order)) ERR_INVALID_CREDIT)
    (asserts! (not (is-eq buyer seller)) ERR_SELF_TRADE)
    (asserts! (>= (get price-per-ton buy-order) (get price-per-ton sell-order)) ERR_INVALID_PRICE)
    
    ;; Execute the trade
    (let (
      (trade-result (unwrap! (execute-trade buyer seller (get credit-id buy-order) trade-amount (get price-per-ton sell-order)) ERR_INVALID_CREDIT))
      (remaining-buy-amount (- (get amount buy-order) trade-amount))
      (remaining-sell-amount (- (get amount sell-order) trade-amount))
    )
      ;; Update or deactivate buy order
      (if (is-eq remaining-buy-amount u0)
        (map-set buy-orders { order-id: buy-order-id } (merge buy-order { is-active: false }))
        (map-set buy-orders { order-id: buy-order-id } (merge buy-order { amount: remaining-buy-amount }))
      )
      
      ;; Update or deactivate sell order
      (if (is-eq remaining-sell-amount u0)
        (map-set sell-orders { order-id: sell-order-id } (merge sell-order { is-active: false }))
        (map-set sell-orders { order-id: sell-order-id } (merge sell-order { amount: remaining-sell-amount }))
      )
      
      (ok trade-result)
    )
  )
)

;; Cancel buy order
(define-public (cancel-buy-order (order-id uint))
  (let (
    (order (unwrap! (map-get? buy-orders { order-id: order-id }) ERR_NOT_FOUND))
  )
    (asserts! (is-eq tx-sender (get buyer order)) ERR_UNAUTHORIZED)
    (asserts! (get is-active order) ERR_ORDER_NOT_ACTIVE)
    
    (map-set buy-orders
      { order-id: order-id }
      (merge order { is-active: false })
    )
    (ok true)
  )
)

;; Cancel sell order
(define-public (cancel-sell-order (order-id uint))
  (let (
    (order (unwrap! (map-get? sell-orders { order-id: order-id }) ERR_NOT_FOUND))
  )
    (asserts! (is-eq tx-sender (get seller order)) ERR_UNAUTHORIZED)
    (asserts! (get is-active order) ERR_ORDER_NOT_ACTIVE)
    
    (map-set sell-orders
      { order-id: order-id }
      (merge order { is-active: false })
    )
    (ok true)
  )
)

;; Read-only Functions

(define-read-only (get-carbon-credit (credit-id uint))
  (map-get? carbon-credits { credit-id: credit-id })
)

(define-read-only (get-user-credit-balance (user principal) (credit-id uint))
  (get-user-balance user credit-id)
)

(define-read-only (get-buy-order (order-id uint))
  (map-get? buy-orders { order-id: order-id })
)

(define-read-only (get-sell-order (order-id uint))
  (map-get? sell-orders { order-id: order-id })
)

(define-read-only (get-trade-history (trade-id uint))
  (map-get? trade-history { trade-id: trade-id })
)

(define-read-only (get-user-statistics (user principal))
  (map-get? user-stats { user: user })
)

(define-read-only (get-market-stats)
  {
    total-volume: (var-get total-volume),
    trading-fee: (var-get trading-fee),
    contract-balance: (var-get contract-balance),
    next-credit-id: (var-get next-credit-id),
    next-order-id: (var-get next-order-id)
  }
)

;; Admin Functions

(define-public (set-trading-fee (new-fee uint))
  (begin
    (asserts! (is-eq tx-sender (var-get admin)) ERR_UNAUTHORIZED)
    (asserts! (<= new-fee u1000) ERR_INVALID_AMOUNT) ;; Max 10% fee
    (var-set trading-fee new-fee)
    (ok true)
  )
)

(define-public (withdraw-fees (amount uint))
  (begin
    (asserts! (is-eq tx-sender (var-get admin)) ERR_UNAUTHORIZED)
    (asserts! (<= amount (var-get contract-balance)) ERR_INSUFFICIENT_BALANCE)
    (var-set contract-balance (- (var-get contract-balance) amount))
    (ok true)
  )
)
