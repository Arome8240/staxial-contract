;; Hospital Registry Contract
;; Manages hospital registration, verification, and reputation on the health platform

;; Traits
(use-trait ft-trait 'SP3FBR2AGK5H9QBDH3EEN6DF8EK8JY7RX8QJ5SVTE.sip-010-trait-ft-standard.sip-010-trait)

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-authorized (err u101))
(define-constant err-not-found (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-status (err u104))
(define-constant err-insufficient-stake (err u105))
(define-constant err-invalid-rating (err u106))
(define-constant err-token-transfer-failed (err u107))

;; Hospital Status
(define-constant STATUS-PENDING u0)
(define-constant STATUS-ACTIVE u1)
(define-constant STATUS-SUSPENDED u2)
(define-constant STATUS-REVOKED u3)

;; Data Variables
(define-data-var minimum-stake uint u10000000000) ;; 10,000 tokens
(define-data-var registration-fee uint u1000000000) ;; 1,000 tokens
(define-data-var health-token-contract principal .health-token)

;; Hospital Data
(define-map hospitals
  principal
  {
    name: (string-utf8 100),
    registration-number: (string-ascii 50),
    physical-address: (string-utf8 200),
    registration-date: uint,
    stake-amount: uint,
    status: uint,
    rating: uint, ;; Out of 100
    total-ratings: uint,
    completed-appointments: uint
  }
)

;; Hospital Specialties (separate map for list handling)
(define-map hospital-specialties
  principal
  (list 20 (string-utf8 50))
)

;; Registration number to address mapping
(define-map registration-to-address
  (string-ascii 50)
  principal
)

;; Hospital addresses list
(define-data-var hospital-count uint u0)
(define-map hospital-by-index
  uint
  principal
)

;; Admins and Verifiers
(define-map admins principal bool)
(define-map verifiers principal bool)

;; Initialize contract owner as admin and verifier
(map-set admins contract-owner true)
(map-set verifiers contract-owner true)

;; Read-only functions

(define-read-only (get-hospital (hospital principal))
  (map-get? hospitals hospital)
)

(define-read-only (get-hospital-specialties (hospital principal))
  (map-get? hospital-specialties hospital)
)

(define-read-only (is-hospital-registered (hospital principal))
  (is-some (map-get? hospitals hospital))
)

(define-read-only (is-hospital-active (hospital principal))
  (match (map-get? hospitals hospital)
    hospital-data (is-eq (get status hospital-data) STATUS-ACTIVE)
    false
  )
)

(define-read-only (get-hospital-by-registration (reg-number (string-ascii 50)))
  (map-get? registration-to-address reg-number)
)

(define-read-only (get-hospital-count)
  (var-get hospital-count)
)

(define-read-only (get-hospital-by-index (index uint))
  (map-get? hospital-by-index index)
)

(define-read-only (get-minimum-stake)
  (var-get minimum-stake)
)

(define-read-only (get-registration-fee)
  (var-get registration-fee)
)

(define-read-only (is-admin (account principal))
  (default-to false (map-get? admins account))
)

(define-read-only (is-verifier (account principal))
  (default-to false (map-get? verifiers account))
)

;; Public functions

;; Register a new hospital
(define-public (register-hospital
  (name (string-utf8 100))
  (registration-number (string-ascii 50))
  (physical-address (string-utf8 200))
  (specialties (list 20 (string-utf8 50)))
  (token-contract <ft-trait>)
)
  (let
    (
      (caller tx-sender)
      (total-required (+ (var-get minimum-stake) (var-get registration-fee)))
      (current-count (var-get hospital-count))
      (new-index (+ current-count u1))
    )
    ;; Validations
    (asserts! (is-none (map-get? hospitals caller)) err-already-exists)
    (asserts! (> (len name) u0) err-invalid-status)
    (asserts! (> (len registration-number) u0) err-invalid-status)
    (asserts! (is-none (map-get? registration-to-address registration-number)) err-already-exists)
    (asserts! (> (len specialties) u0) err-invalid-status)
    
    ;; Transfer tokens (stake + fee)
    (try! (contract-call? token-contract transfer total-required caller (as-contract tx-sender) none))
    
    ;; Store hospital data
    (map-set hospitals caller {
      name: name,
      registration-number: registration-number,
      physical-address: physical-address,
      registration-date: block-height,
      stake-amount: (var-get minimum-stake),
      status: STATUS-PENDING,
      rating: u0,
      total-ratings: u0,
      completed-appointments: u0
    })
    
    (map-set hospital-specialties caller specialties)
    (map-set registration-to-address registration-number caller)
    (map-set hospital-by-index new-index caller)
    (var-set hospital-count new-index)
    
    (print {
      event: "hospital-registered",
      hospital: caller,
      name: name,
      registration-number: registration-number,
      stake-amount: (var-get minimum-stake)
    })
    
    (ok true)
  )
)

;; Verify a pending hospital (verifier only)
(define-public (verify-hospital (hospital principal))
  (let
    (
      (hospital-data (unwrap! (map-get? hospitals hospital) err-not-found))
    )
    (asserts! (is-verifier tx-sender) err-not-authorized)
    (asserts! (is-eq (get status hospital-data) STATUS-PENDING) err-invalid-status)
    
    (map-set hospitals hospital
      (merge hospital-data { status: STATUS-ACTIVE })
    )
    
    (print {
      event: "hospital-verified",
      hospital: hospital,
      verifier: tx-sender
    })
    
    (ok true)
  )
)

;; Suspend a hospital (admin only)
(define-public (suspend-hospital (hospital principal) (reason (string-utf8 256)))
  (let
    (
      (hospital-data (unwrap! (map-get? hospitals hospital) err-not-found))
    )
    (asserts! (is-admin tx-sender) err-not-authorized)
    (asserts! (is-eq (get status hospital-data) STATUS-ACTIVE) err-invalid-status)
    
    (map-set hospitals hospital
      (merge hospital-data { status: STATUS-SUSPENDED })
    )
    
    (print {
      event: "hospital-suspended",
      hospital: hospital,
      reason: reason
    })
    
    (ok true)
  )
)

;; Reactivate a suspended hospital (admin only)
(define-public (reactivate-hospital (hospital principal))
  (let
    (
      (hospital-data (unwrap! (map-get? hospitals hospital) err-not-found))
    )
    (asserts! (is-admin tx-sender) err-not-authorized)
    (asserts! (is-eq (get status hospital-data) STATUS-SUSPENDED) err-invalid-status)
    
    (map-set hospitals hospital
      (merge hospital-data { status: STATUS-ACTIVE })
    )
    
    (print {
      event: "hospital-reactivated",
      hospital: hospital
    })
    
    (ok true)
  )
)

;; Revoke a hospital (admin only)
(define-public (revoke-hospital (hospital principal) (reason (string-utf8 256)))
  (let
    (
      (hospital-data (unwrap! (map-get? hospitals hospital) err-not-found))
    )
    (asserts! (is-admin tx-sender) err-not-authorized)
    (asserts! (not (is-eq (get status hospital-data) STATUS-REVOKED)) err-invalid-status)
    
    (map-set hospitals hospital
      (merge hospital-data { status: STATUS-REVOKED })
    )
    
    (print {
      event: "hospital-revoked",
      hospital: hospital,
      reason: reason
    })
    
    (ok true)
  )
)

;; Update hospital information
(define-public (update-hospital-info
  (name (string-utf8 100))
  (physical-address (string-utf8 200))
  (specialties (list 20 (string-utf8 50)))
)
  (let
    (
      (caller tx-sender)
      (hospital-data (unwrap! (map-get? hospitals caller) err-not-found))
    )
    (asserts! (> (len name) u0) err-invalid-status)
    (asserts! (> (len specialties) u0) err-invalid-status)
    
    (map-set hospitals caller
      (merge hospital-data {
        name: name,
        physical-address: physical-address
      })
    )
    
    (map-set hospital-specialties caller specialties)
    
    (print {
      event: "hospital-updated",
      hospital: caller
    })
    
    (ok true)
  )
)

;; Increase stake
(define-public (increase-stake (amount uint) (token-contract <ft-trait>))
  (let
    (
      (caller tx-sender)
      (hospital-data (unwrap! (map-get? hospitals caller) err-not-found))
      (new-stake (+ (get stake-amount hospital-data) amount))
    )
    (asserts! (> amount u0) err-insufficient-stake)
    
    (try! (contract-call? token-contract transfer amount caller (as-contract tx-sender) none))
    
    (map-set hospitals caller
      (merge hospital-data { stake-amount: new-stake })
    )
    
    (print {
      event: "stake-increased",
      hospital: caller,
      amount: amount,
      new-total: new-stake
    })
    
    (ok true)
  )
)

;; Withdraw excess stake
(define-public (withdraw-stake (amount uint) (token-contract <ft-trait>))
  (let
    (
      (caller tx-sender)
      (hospital-data (unwrap! (map-get? hospitals caller) err-not-found))
      (current-stake (get stake-amount hospital-data))
      (new-stake (- current-stake amount))
    )
    (asserts! (is-eq (get status hospital-data) STATUS-ACTIVE) err-invalid-status)
    (asserts! (> amount u0) err-insufficient-stake)
    (asserts! (>= new-stake (var-get minimum-stake)) err-insufficient-stake)
    
    (try! (as-contract (contract-call? token-contract transfer amount tx-sender caller none)))
    
    (map-set hospitals caller
      (merge hospital-data { stake-amount: new-stake })
    )
    
    (print {
      event: "stake-withdrawn",
      hospital: caller,
      amount: amount,
      remaining: new-stake
    })
    
    (ok true)
  )
)

;; Rate a hospital
(define-public (rate-hospital (hospital principal) (rating uint))
  (let
    (
      (hospital-data (unwrap! (map-get? hospitals hospital) err-not-found))
      (current-rating (get rating hospital-data))
      (total-ratings (get total-ratings hospital-data))
      (total-score (+ (* current-rating total-ratings) rating))
      (new-total-ratings (+ total-ratings u1))
      (new-rating (/ total-score new-total-ratings))
    )
    (asserts! (is-eq (get status hospital-data) STATUS-ACTIVE) err-invalid-status)
    (asserts! (and (>= rating u1) (<= rating u100)) err-invalid-rating)
    
    (map-set hospitals hospital
      (merge hospital-data {
        rating: new-rating,
        total-ratings: new-total-ratings
      })
    )
    
    (print {
      event: "hospital-rated",
      hospital: hospital,
      rating: rating,
      new-average: new-rating
    })
    
    (ok true)
  )
)

;; Increment completed appointments
(define-public (increment-completed-appointments (hospital principal))
  (let
    (
      (hospital-data (unwrap! (map-get? hospitals hospital) err-not-found))
      (new-count (+ (get completed-appointments hospital-data) u1))
    )
    (map-set hospitals hospital
      (merge hospital-data { completed-appointments: new-count })
    )
    
    (ok true)
  )
)

;; Admin functions

(define-public (add-admin (admin principal))
  (begin
    (asserts! (is-admin tx-sender) err-not-authorized)
    (map-set admins admin true)
    (print { event: "admin-added", admin: admin })
    (ok true)
  )
)

(define-public (remove-admin (admin principal))
  (begin
    (asserts! (is-admin tx-sender) err-not-authorized)
    (asserts! (not (is-eq admin contract-owner)) err-not-authorized)
    (map-set admins admin false)
    (print { event: "admin-removed", admin: admin })
    (ok true)
  )
)

(define-public (add-verifier (verifier principal))
  (begin
    (asserts! (is-admin tx-sender) err-not-authorized)
    (map-set verifiers verifier true)
    (print { event: "verifier-added", verifier: verifier })
    (ok true)
  )
)

(define-public (remove-verifier (verifier principal))
  (begin
    (asserts! (is-admin tx-sender) err-not-authorized)
    (map-set verifiers verifier false)
    (print { event: "verifier-removed", verifier: verifier })
    (ok true)
  )
)

(define-public (update-minimum-stake (new-minimum uint))
  (begin
    (asserts! (is-admin tx-sender) err-not-authorized)
    (var-set minimum-stake new-minimum)
    (print { event: "minimum-stake-updated", amount: new-minimum })
    (ok true)
  )
)

(define-public (update-registration-fee (new-fee uint))
  (begin
    (asserts! (is-admin tx-sender) err-not-authorized)
    (var-set registration-fee new-fee)
    (print { event: "registration-fee-updated", amount: new-fee })
    (ok true)
  )
)

(define-public (withdraw-fees (amount uint) (recipient principal) (token-contract <ft-trait>))
  (begin
    (asserts! (is-admin tx-sender) err-not-authorized)
    (try! (as-contract (contract-call? token-contract transfer amount tx-sender recipient none)))
    (print { event: "fees-withdrawn", amount: amount, recipient: recipient })
    (ok true)
  )
)
