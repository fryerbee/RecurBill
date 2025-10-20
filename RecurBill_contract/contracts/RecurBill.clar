;; title: RecurBill
;; version: 1.0.0
;; summary: A recurring payment protocol with flexible billing cycles, grace periods, and dunning management
;; description: This contract enables merchants to set up recurring billing subscriptions with automatic payments,
;;              grace periods for failed payments, and dunning management to handle payment failures.

;; traits
;;

;; token definitions
;;

;; constants
;;
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-params (err u104))
(define-constant err-subscription-inactive (err u105))
(define-constant err-payment-failed (err u106))
(define-constant err-insufficient-balance (err u107))
(define-constant err-grace-period-active (err u108))
(define-constant err-subscription-cancelled (err u109))

;; Billing cycle constants (in blocks)
(define-constant CYCLE-DAILY u144)      ;; ~24 hours at 10 min/block
(define-constant CYCLE-WEEKLY u1008)    ;; ~7 days
(define-constant CYCLE-MONTHLY u4320)   ;; ~30 days
(define-constant CYCLE-YEARLY u52560)   ;; ~365 days

;; data vars
;;
(define-data-var subscription-nonce uint u0)

;; data maps
;;

;; Subscription plans created by merchants
(define-map subscription-plans
  { plan-id: uint }
  {
    merchant: principal,
    name: (string-ascii 50),
    amount: uint,
    billing-cycle: uint,
    grace-period: uint,  ;; blocks before subscription is suspended
    max-retries: uint,   ;; maximum payment retry attempts
    active: bool
  }
)

;; Individual customer subscriptions
(define-map subscriptions
  { subscription-id: uint }
  {
    plan-id: uint,
    subscriber: principal,
    merchant: principal,
    start-block: uint,
    next-payment-block: uint,
    amount: uint,
    billing-cycle: uint,
    grace-period: uint,
    status: (string-ascii 20),  ;; "active", "suspended", "cancelled"
    failed-payments: uint,
    max-retries: uint,
    last-payment-block: uint
  }
)

;; Payment history
(define-map payment-history
  { subscription-id: uint, payment-index: uint }
  {
    amount: uint,
    payment-block: uint,
    status: (string-ascii 20),  ;; "success", "failed", "retry"
    subscriber: principal,
    merchant: principal
  }
)

;; Track payment count per subscription
(define-map subscription-payment-count
  { subscription-id: uint }
  { count: uint }
)

;; Dunning management - track failed payment attempts
(define-map dunning-status
  { subscription-id: uint }
  {
    retry-count: uint,
    last-retry-block: uint,
    next-retry-block: uint,
    in-grace-period: bool
  }
)

;; public functions
;;

;; Create a new subscription plan
(define-public (create-subscription-plan
    (name (string-ascii 50))
    (amount uint)
    (billing-cycle uint)
    (grace-period uint)
    (max-retries uint))
  (let
    (
      (plan-id (var-get subscription-nonce))
    )
    (asserts! (> amount u0) err-invalid-params)
    (asserts! (> billing-cycle u0) err-invalid-params)
    (asserts! (<= max-retries u10) err-invalid-params)

    (map-set subscription-plans
      { plan-id: plan-id }
      {
        merchant: tx-sender,
        name: name,
        amount: amount,
        billing-cycle: billing-cycle,
        grace-period: grace-period,
        max-retries: max-retries,
        active: true
      }
    )

    (var-set subscription-nonce (+ plan-id u1))
    (ok plan-id)
  )
)

;; Subscribe to a plan
(define-public (subscribe (plan-id uint))
  (let
    (
      (plan (unwrap! (map-get? subscription-plans { plan-id: plan-id }) err-not-found))
      (subscription-id (var-get subscription-nonce))
    )
    (asserts! (get active plan) err-subscription-inactive)

    ;; Make initial payment
    (try! (stx-transfer? (get amount plan) tx-sender (get merchant plan)))

    (map-set subscriptions
      { subscription-id: subscription-id }
      {
        plan-id: plan-id,
        subscriber: tx-sender,
        merchant: (get merchant plan),
        start-block: stacks-block-height,
        next-payment-block: (+ stacks-block-height (get billing-cycle plan)),
        amount: (get amount plan),
        billing-cycle: (get billing-cycle plan),
        grace-period: (get grace-period plan),
        status: "active",
        failed-payments: u0,
        max-retries: (get max-retries plan),
        last-payment-block: stacks-block-height
      }
    )

    ;; Record initial payment
    (map-set payment-history
      { subscription-id: subscription-id, payment-index: u0 }
      {
        amount: (get amount plan),
        payment-block: stacks-block-height,
        status: "success",
        subscriber: tx-sender,
        merchant: (get merchant plan)
      }
    )

    (map-set subscription-payment-count
      { subscription-id: subscription-id }
      { count: u1 }
    )

    (var-set subscription-nonce (+ subscription-id u1))
    (ok subscription-id)
  )
)

;; Process a recurring payment
(define-public (process-payment (subscription-id uint))
  (let
    (
      (subscription (unwrap! (map-get? subscriptions { subscription-id: subscription-id }) err-not-found))
      (payment-count (default-to { count: u0 } (map-get? subscription-payment-count { subscription-id: subscription-id })))
    )
    (asserts! (is-eq (get status subscription) "active") err-subscription-inactive)
    (asserts! (>= stacks-block-height (get next-payment-block subscription)) err-invalid-params)

    (match (stx-transfer? (get amount subscription) (get subscriber subscription) (get merchant subscription))
      success
        (begin
          ;; Payment successful
          (map-set subscriptions
            { subscription-id: subscription-id }
            (merge subscription {
              next-payment-block: (+ stacks-block-height (get billing-cycle subscription)),
              last-payment-block: stacks-block-height,
              failed-payments: u0
            })
          )

          ;; Record payment
          (map-set payment-history
            { subscription-id: subscription-id, payment-index: (get count payment-count) }
            {
              amount: (get amount subscription),
              payment-block: stacks-block-height,
              status: "success",
              subscriber: (get subscriber subscription),
              merchant: (get merchant subscription)
            }
          )

          (map-set subscription-payment-count
            { subscription-id: subscription-id }
            { count: (+ (get count payment-count) u1) }
          )

          ;; Clear dunning status if exists
          (map-delete dunning-status { subscription-id: subscription-id })

          (ok true)
        )
      error
        (begin
          ;; Payment failed - initiate dunning process
          (handle-payment-failure subscription-id subscription payment-count)
          (ok false)
        )
    )
  )
)

;; Cancel a subscription
(define-public (cancel-subscription (subscription-id uint))
  (let
    (
      (subscription (unwrap! (map-get? subscriptions { subscription-id: subscription-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get subscriber subscription)) err-unauthorized)
    (asserts! (not (is-eq (get status subscription) "cancelled")) err-subscription-cancelled)

    (map-set subscriptions
      { subscription-id: subscription-id }
      (merge subscription { status: "cancelled" })
    )

    (ok true)
  )
)

;; Retry a failed payment (can be called by anyone)
(define-public (retry-payment (subscription-id uint))
  (let
    (
      (subscription (unwrap! (map-get? subscriptions { subscription-id: subscription-id }) err-not-found))
      (dunning (unwrap! (map-get? dunning-status { subscription-id: subscription-id }) err-not-found))
      (payment-count (default-to { count: u0 } (map-get? subscription-payment-count { subscription-id: subscription-id })))
    )
    (asserts! (>= stacks-block-height (get next-retry-block dunning)) err-invalid-params)
    (asserts! (< (get retry-count dunning) (get max-retries subscription)) err-invalid-params)
    (asserts! (get in-grace-period dunning) err-grace-period-active)

    (match (stx-transfer? (get amount subscription) (get subscriber subscription) (get merchant subscription))
      success
        (begin
          ;; Retry successful
          (map-set subscriptions
            { subscription-id: subscription-id }
            (merge subscription {
              status: "active",
              next-payment-block: (+ stacks-block-height (get billing-cycle subscription)),
              last-payment-block: stacks-block-height,
              failed-payments: u0
            })
          )

          ;; Record payment
          (map-set payment-history
            { subscription-id: subscription-id, payment-index: (get count payment-count) }
            {
              amount: (get amount subscription),
              payment-block: stacks-block-height,
              status: "success",
              subscriber: (get subscriber subscription),
              merchant: (get merchant subscription)
            }
          )

          (map-set subscription-payment-count
            { subscription-id: subscription-id }
            { count: (+ (get count payment-count) u1) }
          )

          ;; Clear dunning status
          (map-delete dunning-status { subscription-id: subscription-id })

          (ok true)
        )
      error
        (begin
          ;; Retry failed
          (let
            (
              (new-retry-count (+ (get retry-count dunning) u1))
            )
            (if (>= new-retry-count (get max-retries subscription))
              ;; Max retries reached - suspend subscription
              (begin
                (map-set subscriptions
                  { subscription-id: subscription-id }
                  (merge subscription { status: "suspended" })
                )
                (map-delete dunning-status { subscription-id: subscription-id })
                (ok false)
              )
              ;; Update dunning status for next retry
              (begin
                (map-set dunning-status
                  { subscription-id: subscription-id }
                  (merge dunning {
                    retry-count: new-retry-count,
                    last-retry-block: stacks-block-height,
                    next-retry-block: (+ stacks-block-height CYCLE-DAILY)
                  })
                )

                ;; Record retry attempt
                (map-set payment-history
                  { subscription-id: subscription-id, payment-index: (get count payment-count) }
                  {
                    amount: (get amount subscription),
                    payment-block: stacks-block-height,
                    status: "retry",
                    subscriber: (get subscriber subscription),
                    merchant: (get merchant subscription)
                  }
                )

                (map-set subscription-payment-count
                  { subscription-id: subscription-id }
                  { count: (+ (get count payment-count) u1) }
                )

                (ok false)
              )
            )
          )
        )
    )
  )
)

;; Update subscription plan (merchant only)
(define-public (update-plan
    (plan-id uint)
    (name (string-ascii 50))
    (amount uint)
    (billing-cycle uint)
    (grace-period uint)
    (max-retries uint)
    (active bool))
  (let
    (
      (plan (unwrap! (map-get? subscription-plans { plan-id: plan-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get merchant plan)) err-unauthorized)
    (asserts! (> amount u0) err-invalid-params)
    (asserts! (> billing-cycle u0) err-invalid-params)

    (map-set subscription-plans
      { plan-id: plan-id }
      {
        merchant: (get merchant plan),
        name: name,
        amount: amount,
        billing-cycle: billing-cycle,
        grace-period: grace-period,
        max-retries: max-retries,
        active: active
      }
    )

    (ok true)
  )
)

;; read only functions
;;

;; Get subscription plan details
(define-read-only (get-plan (plan-id uint))
  (map-get? subscription-plans { plan-id: plan-id })
)

;; Get subscription details
(define-read-only (get-subscription (subscription-id uint))
  (map-get? subscriptions { subscription-id: subscription-id })
)

;; Get payment history
(define-read-only (get-payment (subscription-id uint) (payment-index uint))
  (map-get? payment-history { subscription-id: subscription-id, payment-index: payment-index })
)

;; Get dunning status
(define-read-only (get-dunning-status (subscription-id uint))
  (map-get? dunning-status { subscription-id: subscription-id })
)

;; Check if payment is due
(define-read-only (is-payment-due (subscription-id uint))
  (match (map-get? subscriptions { subscription-id: subscription-id })
    subscription
      (ok (>= stacks-block-height (get next-payment-block subscription)))
    err-not-found
  )
)

;; Get total payment count for subscription
(define-read-only (get-payment-count (subscription-id uint))
  (ok (get count (default-to { count: u0 } (map-get? subscription-payment-count { subscription-id: subscription-id }))))
)

;; Get current subscription nonce
(define-read-only (get-subscription-nonce)
  (ok (var-get subscription-nonce))
)

;; private functions
;;

;; Handle payment failure and initiate dunning
(define-private (handle-payment-failure
    (subscription-id uint)
    (subscription (tuple
      (plan-id uint)
      (subscriber principal)
      (merchant principal)
      (start-block uint)
      (next-payment-block uint)
      (amount uint)
      (billing-cycle uint)
      (grace-period uint)
      (status (string-ascii 20))
      (failed-payments uint)
      (max-retries uint)
      (last-payment-block uint)))
    (payment-count (tuple (count uint))))
  (let
    (
      (new-failed-count (+ (get failed-payments subscription) u1))
    )
    ;; Update subscription with failed payment
    (map-set subscriptions
      { subscription-id: subscription-id }
      (merge subscription {
        failed-payments: new-failed-count
      })
    )

    ;; Record failed payment
    (map-set payment-history
      { subscription-id: subscription-id, payment-index: (get count payment-count) }
      {
        amount: (get amount subscription),
        payment-block: stacks-block-height,
        status: "failed",
        subscriber: (get subscriber subscription),
        merchant: (get merchant subscription)
      }
    )

    (map-set subscription-payment-count
      { subscription-id: subscription-id }
      { count: (+ (get count payment-count) u1) }
    )

    ;; Initialize dunning status
    (map-set dunning-status
      { subscription-id: subscription-id }
      {
        retry-count: u0,
        last-retry-block: stacks-block-height,
        next-retry-block: (+ stacks-block-height CYCLE-DAILY),
        in-grace-period: true
      }
    )

    true
  )
)
