;; BondGreen - Green Bond Tokenization Platform
;; A decentralized platform for tokenizing green bonds to fund renewable energy projects

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-invalid-amount (err u102))
(define-constant err-bond-not-active (err u103))
(define-constant err-insufficient-funds (err u104))
(define-constant err-already-claimed (err u105))
(define-constant err-not-mature (err u106))
(define-constant err-invalid-status (err u107))
(define-constant err-no-investment (err u108))
(define-constant err-bond-closed (err u109))
(define-constant err-minimum-not-met (err u110))
(define-constant err-invalid-params (err u111))

;; Bond status constants
(define-constant status-pending u0)
(define-constant status-active u1)
(define-constant status-funded u2)
(define-constant status-construction u3)
(define-constant status-operational u4)
(define-constant status-mature u5)
(define-constant status-closed u6)

;; Data Variables
(define-data-var bond-nonce uint u0)
(define-data-var milestone-nonce uint u0)
(define-data-var interest-payment-nonce uint u0)

;; Data Maps

;; Bond information storage
(define-map bonds
  { bond-id: uint }
  {
    issuer: principal,
    bond-name: (string-ascii 100),
    project-type: (string-ascii 50),
    target-amount: uint,
    raised-amount: uint,
    interest-rate: uint,
    maturity-blocks: uint,
    issue-block: uint,
    min-investment: uint,
    energy-capacity: uint,
    location: (string-ascii 100),
    status: uint,
    total-investors: uint
  }
)

;; Investment tracking per investor per bond
(define-map investments
  { bond-id: uint, investor: principal }
  {
    amount: uint,
    investment-block: uint,
    interest-claimed: uint
  }
)

;; Project milestones tracking
(define-map milestones
  { milestone-id: uint }
  {
    bond-id: uint,
    description: (string-ascii 200),
    completion-block: uint,
    recorded-by: principal
  }
)

;; Interest payment records
(define-map interest-payments
  { payment-id: uint }
  {
    bond-id: uint,
    payment-block: uint,
    total-amount: uint,
    interest-rate-applied: uint
  }
)

;; Bond investor list for tracking
(define-map bond-investors
  { bond-id: uint, index: uint }
  { investor: principal }
)

;; Private Functions

;; Calculate interest amount for an investment
(define-private (calculate-interest (principal-amount uint) (rate uint))
  (/ (* principal-amount rate) u10000)
)

;; Verify bond exists
(define-private (bond-exists (bond-id uint))
  (is-some (map-get? bonds { bond-id: bond-id }))
)

;; Check if caller is contract owner
(define-private (is-contract-owner)
  (is-eq tx-sender contract-owner)
)

;; Get bond status
(define-private (get-bond-status (bond-id uint))
  (match (map-get? bonds { bond-id: bond-id })
    bond-data (some (get status bond-data))
    none
  )
)

;; Public Functions

;; Create a new green bond offering
(define-public (create-green-bond 
    (bond-name (string-ascii 100))
    (project-type (string-ascii 50))
    (target-amount uint)
    (interest-rate uint)
    (maturity-blocks uint)
    (min-investment uint)
    (energy-capacity uint)
    (location (string-ascii 100)))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (asserts! (> target-amount u0) err-invalid-params)
    (asserts! (> interest-rate u0) err-invalid-params)
    (asserts! (> maturity-blocks u0) err-invalid-params)
    (asserts! (> min-investment u0) err-invalid-params)
    
    (let
      (
        (new-bond-id (+ (var-get bond-nonce) u1))
      )
      (map-set bonds
        { bond-id: new-bond-id }
        {
          issuer: tx-sender,
          bond-name: bond-name,
          project-type: project-type,
          target-amount: target-amount,
          raised-amount: u0,
          interest-rate: interest-rate,
          maturity-blocks: maturity-blocks,
          issue-block: stacks-block-height,
          min-investment: min-investment,
          energy-capacity: energy-capacity,
          location: location,
          status: status-active,
          total-investors: u0
        }
      )
      (var-set bond-nonce new-bond-id)
      (ok new-bond-id)
    )
  )
)

;; Invest in a green bond
(define-public (invest-in-bond (bond-id uint) (amount uint))
  (let
    (
      (bond (unwrap! (map-get? bonds { bond-id: bond-id }) err-not-found))
      (current-investment (default-to 
        { amount: u0, investment-block: u0, interest-claimed: u0 }
        (map-get? investments { bond-id: bond-id, investor: tx-sender })
      ))
      (new-raised (+ (get raised-amount bond) amount))
    )
    (asserts! (is-eq (get status bond) status-active) err-bond-not-active)
    (asserts! (>= amount (get min-investment bond)) err-minimum-not-met)
    (asserts! (<= new-raised (get target-amount bond)) err-invalid-amount)
    
    ;; Transfer STX from investor to contract
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    
    ;; Update investment record
    (map-set investments
      { bond-id: bond-id, investor: tx-sender }
      {
        amount: (+ (get amount current-investment) amount),
        investment-block: stacks-block-height,
        interest-claimed: (get interest-claimed current-investment)
      }
    )
    
    ;; Update bond record
    (map-set bonds
      { bond-id: bond-id }
      (merge bond {
        raised-amount: new-raised,
        total-investors: (if (is-eq (get amount current-investment) u0)
          (+ (get total-investors bond) u1)
          (get total-investors bond)
        )
      })
    )
    
    ;; Store investor in list if new
    (if (is-eq (get amount current-investment) u0)
      (map-set bond-investors
        { bond-id: bond-id, index: (get total-investors bond) }
        { investor: tx-sender }
      )
      true
    )
    
    (ok true)
  )
)

;; Update bond status (owner only)
(define-public (update-bond-status (bond-id uint) (new-status uint))
  (let
    (
      (bond (unwrap! (map-get? bonds { bond-id: bond-id }) err-not-found))
    )
    (asserts! (is-contract-owner) err-owner-only)
    (asserts! (<= new-status status-closed) err-invalid-status)
    
    (map-set bonds
      { bond-id: bond-id }
      (merge bond { status: new-status })
    )
    (ok true)
  )
)

;; Record a project milestone
(define-public (record-milestone 
    (bond-id uint)
    (description (string-ascii 200)))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (asserts! (bond-exists bond-id) err-not-found)
    
    (let
      (
        (new-milestone-id (+ (var-get milestone-nonce) u1))
      )
      (map-set milestones
        { milestone-id: new-milestone-id }
        {
          bond-id: bond-id,
          description: description,
          completion-block: stacks-block-height,
          recorded-by: tx-sender
        }
      )
      (var-set milestone-nonce new-milestone-id)
      (ok new-milestone-id)
    )
  )
)

;; Distribute interest to investors
(define-public (distribute-interest (bond-id uint))
  (let
    (
      (bond (unwrap! (map-get? bonds { bond-id: bond-id }) err-not-found))
      (payment-id (+ (var-get interest-payment-nonce) u1))
      (total-interest (calculate-interest (get raised-amount bond) (get interest-rate bond)))
    )
    (asserts! (is-contract-owner) err-owner-only)
    (asserts! (>= (get status bond) status-operational) err-bond-not-active)
    
    ;; Record interest payment
    (map-set interest-payments
      { payment-id: payment-id }
      {
        bond-id: bond-id,
        payment-block: stacks-block-height,
        total-amount: total-interest,
        interest-rate-applied: (get interest-rate bond)
      }
    )
    (var-set interest-payment-nonce payment-id)
    (ok payment-id)
  )
)

;; Claim interest payment
(define-public (claim-interest (bond-id uint) (payment-id uint))
  (let
    (
      (bond (unwrap! (map-get? bonds { bond-id: bond-id }) err-not-found))
      (investment (unwrap! (map-get? investments { bond-id: bond-id, investor: tx-sender }) err-no-investment))
      (payment (unwrap! (map-get? interest-payments { payment-id: payment-id }) err-not-found))
      (investor-interest (calculate-interest (get amount investment) (get interest-rate bond)))
    )
    (asserts! (is-eq (get bond-id payment) bond-id) err-invalid-params)
    (asserts! (is-eq (get interest-claimed investment) u0) err-already-claimed)
    
    ;; Transfer interest to investor
    (try! (as-contract (stx-transfer? investor-interest tx-sender tx-sender)))
    
    ;; Update investment record
    (map-set investments
      { bond-id: bond-id, investor: tx-sender }
      (merge investment { interest-claimed: investor-interest })
    )
    
    (ok investor-interest)
  )
)

;; Redeem bond at maturity
(define-public (redeem-bond (bond-id uint))
  (let
    (
      (bond (unwrap! (map-get? bonds { bond-id: bond-id }) err-not-found))
      (investment (unwrap! (map-get? investments { bond-id: bond-id, investor: tx-sender }) err-no-investment))
      (maturity-block (+ (get issue-block bond) (get maturity-blocks bond)))
    )
    (asserts! (is-eq (get status bond) status-mature) err-not-mature)
    (asserts! (>= stacks-block-height maturity-block) err-not-mature)
    (asserts! (> (get amount investment) u0) err-no-investment)
    
    ;; Transfer principal back to investor
    (try! (as-contract (stx-transfer? (get amount investment) tx-sender tx-sender)))
    
    ;; Clear investment record
    (map-set investments
      { bond-id: bond-id, investor: tx-sender }
      (merge investment { amount: u0 })
    )
    
    (ok (get amount investment))
  )
)

;; Read-only functions

;; Get bond details
(define-read-only (get-bond-details (bond-id uint))
  (ok (unwrap! (map-get? bonds { bond-id: bond-id }) err-not-found))
)

;; Get investor position
(define-read-only (get-investor-position (bond-id uint) (investor principal))
  (ok (unwrap! (map-get? investments { bond-id: bond-id, investor: investor }) err-not-found))
)

;; Get milestone details
(define-read-only (get-milestone (milestone-id uint))
  (ok (unwrap! (map-get? milestones { milestone-id: milestone-id }) err-not-found))
)

;; Get interest payment details
(define-read-only (get-interest-payment (payment-id uint))
  (ok (unwrap! (map-get? interest-payments { payment-id: payment-id }) err-not-found))
)

;; Get total bonds created
(define-read-only (get-total-bonds)
  (ok (var-get bond-nonce))
)

;; Get total milestones
(define-read-only (get-total-milestones)
  (ok (var-get milestone-nonce))
)

;; Get total interest payments
(define-read-only (get-total-interest-payments)
  (ok (var-get interest-payment-nonce))
)

;; Check if bond is mature
(define-read-only (is-bond-mature (bond-id uint))
  (match (map-get? bonds { bond-id: bond-id })
    bond-data
      (let
        (
          (maturity-block (+ (get issue-block bond-data) (get maturity-blocks bond-data)))
        )
        (ok (>= stacks-block-height maturity-block))
      )
    err-not-found
  )
)

;; Calculate potential interest for an investment amount
(define-read-only (calculate-potential-interest (bond-id uint) (amount uint))
  (match (map-get? bonds { bond-id: bond-id })
    bond-data (ok (calculate-interest amount (get interest-rate bond-data)))
    err-not-found
  )
)

;; Get bond funding progress percentage (basis points)
(define-read-only (get-funding-progress (bond-id uint))
  (match (map-get? bonds { bond-id: bond-id })
    bond-data 
      (ok (/ (* (get raised-amount bond-data) u10000) (get target-amount bond-data)))
    err-not-found
  )
)

;; Get investor in bond by index
(define-read-only (get-bond-investor (bond-id uint) (index uint))
  (ok (unwrap! (map-get? bond-investors { bond-id: bond-id, index: index }) err-not-found))
)

;; Get contract owner
(define-read-only (get-contract-owner)
  (ok contract-owner)
)

;; title: green-bond-platform
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

