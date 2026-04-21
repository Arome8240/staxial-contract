;; Prescriptions Contract
;; Manages prescription issuance, verification, pharmacy fulfillment, and expiry

;; Traits
(impl-trait 'SP3FBR2AGK5H9QBDH3EEN6DF8EK8JY7RX8QJ5SVTE.sip-010-trait-ft-standard.sip-010-trait)

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-status (err u104))
(define-constant err-expired (err u105))
(define-constant err-already-fulfilled (err u106))
(define-constant err-not-verified-hospital (err u107))
(define-constant err-not-verified-pharmacy (err u108))

;; Data Variables
(define-data-var prescription-nonce uint u0)
(define-data-var pharmacy-nonce uint u0)

;; Data Maps

;; Prescription details
(define-map prescriptions
  { prescription-id: uint }
  {
    patient: principal,
    hospital: principal,
    doctor: principal,
    issued-at: uint,
    expires-at: uint,
    diagnosis: (string-ascii 500),
    notes: (string-ascii 1000),
    status: (string-ascii 20),
    fulfilled-by: (optional principal),
    fulfilled-at: (optional uint)
  }
)

;; Medications in a prescription
(define-map prescription-medications
  { prescription-id: uint, medication-index: uint }
  {
    name: (string-ascii 200),
    dosage: (string-ascii 100),
    frequency: (string-ascii 100),
    duration: (string-ascii 100),
    quantity: uint,
    instructions: (string-ascii 500)
  }
)

;; Track medication count per prescription
(define-map prescription-medication-count
  { prescription-id: uint }
  { count: uint }
)

;; Pharmacy registry
(define-map pharmacies
  { pharmacy-id: uint }
  {
    owner: principal,
    name: (string-ascii 200),
    license-number: (string-ascii 100),
    location: (string-ascii 500),
    verified: bool,
    active: bool,
    registered-at: uint
  }
)

;; Pharmacy principal to ID mapping
(define-map pharmacy-principals
  { owner: principal }
  { pharmacy-id: uint }
)

;; Patient prescriptions list
(define-map patient-prescriptions
  { patient: principal, index: uint }
  { prescription-id: uint }
)

(define-map patient-prescription-count
  { patient: principal }
  { count: uint }
)

;; Read-only functions

(define-read-only (get-prescription (prescription-id uint))
  (map-get? prescriptions { prescription-id: prescription-id })
)

(define-read-only (get-medication (prescription-id uint) (medication-index uint))
  (map-get? prescription-medications 
    { prescription-id: prescription-id, medication-index: medication-index }
  )
)

(define-read-only (get-medication-count (prescription-id uint))
  (default-to 
    { count: u0 }
    (map-get? prescription-medication-count { prescription-id: prescription-id })
  )
)

(define-read-only (get-pharmacy (pharmacy-id uint))
  (map-get? pharmacies { pharmacy-id: pharmacy-id })
)

(define-read-only (get-pharmacy-by-principal (owner principal))
  (match (map-get? pharmacy-principals { owner: owner })
    pharmacy-data (map-get? pharmacies { pharmacy-id: (get pharmacy-id pharmacy-data) })
    none
  )
)

(define-read-only (get-patient-prescription (patient principal) (index uint))
  (match (map-get? patient-prescriptions { patient: patient, index: index })
    prescription-data (map-get? prescriptions { prescription-id: (get prescription-id prescription-data) })
    none
  )
)

(define-read-only (get-patient-prescription-count (patient principal))
  (default-to 
    { count: u0 }
    (map-get? patient-prescription-count { patient: patient })
  )
)

(define-read-only (is-prescription-valid (prescription-id uint))
  (match (map-get? prescriptions { prescription-id: prescription-id })
    prescription
      (and
        (is-eq (get status prescription) "active")
        (> (get expires-at prescription) block-height)
      )
    false
  )
)

(define-read-only (is-pharmacy-verified (pharmacy-id uint))
  (match (map-get? pharmacies { pharmacy-id: pharmacy-id })
    pharmacy (and (get verified pharmacy) (get active pharmacy))
    false
  )
)

;; Private functions

(define-private (is-verified-hospital (hospital principal))
  (match (contract-call? .hospital-registry get-hospital-by-principal hospital)
    hospital-data 
      (and 
        (get verified hospital-data)
        (is-eq (get status hospital-data) "active")
      )
    false
  )
)

;; Public functions

;; Pharmacy Management

(define-public (register-pharmacy 
  (name (string-ascii 200))
  (license-number (string-ascii 100))
  (location (string-ascii 500))
)
  (let
    (
      (pharmacy-id (+ (var-get pharmacy-nonce) u1))
      (existing-pharmacy (map-get? pharmacy-principals { owner: tx-sender }))
    )
    (asserts! (is-none existing-pharmacy) err-already-exists)
    
    (map-set pharmacies
      { pharmacy-id: pharmacy-id }
      {
        owner: tx-sender,
        name: name,
        license-number: license-number,
        location: location,
        verified: false,
        active: true,
        registered-at: block-height
      }
    )
    
    (map-set pharmacy-principals
      { owner: tx-sender }
      { pharmacy-id: pharmacy-id }
    )
    
    (var-set pharmacy-nonce pharmacy-id)
    (ok pharmacy-id)
  )
)

(define-public (verify-pharmacy (pharmacy-id uint))
  (let
    (
      (pharmacy (unwrap! (map-get? pharmacies { pharmacy-id: pharmacy-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set pharmacies
      { pharmacy-id: pharmacy-id }
      (merge pharmacy { verified: true })
    )
    
    (ok true)
  )
)

(define-public (update-pharmacy-status (pharmacy-id uint) (active bool))
  (let
    (
      (pharmacy (unwrap! (map-get? pharmacies { pharmacy-id: pharmacy-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set pharmacies
      { pharmacy-id: pharmacy-id }
      (merge pharmacy { active: active })
    )
    
    (ok true)
  )
)

;; Prescription Management

(define-public (issue-prescription
  (patient principal)
  (doctor principal)
  (expires-in-blocks uint)
  (diagnosis (string-ascii 500))
  (notes (string-ascii 1000))
)
  (let
    (
      (prescription-id (+ (var-get prescription-nonce) u1))
      (patient-count (get count (get-patient-prescription-count patient)))
    )
    (asserts! (is-verified-hospital tx-sender) err-not-verified-hospital)
    
    (map-set prescriptions
      { prescription-id: prescription-id }
      {
        patient: patient,
        hospital: tx-sender,
        doctor: doctor,
        issued-at: block-height,
        expires-at: (+ block-height expires-in-blocks),
        diagnosis: diagnosis,
        notes: notes,
        status: "active",
        fulfilled-by: none,
        fulfilled-at: none
      }
    )
    
    ;; Add to patient's prescription list
    (map-set patient-prescriptions
      { patient: patient, index: patient-count }
      { prescription-id: prescription-id }
    )
    
    (map-set patient-prescription-count
      { patient: patient }
      { count: (+ patient-count u1) }
    )
    
    (var-set prescription-nonce prescription-id)
    (ok prescription-id)
  )
)

(define-public (add-medication
  (prescription-id uint)
  (name (string-ascii 200))
  (dosage (string-ascii 100))
  (frequency (string-ascii 100))
  (duration (string-ascii 100))
  (quantity uint)
  (instructions (string-ascii 500))
)
  (let
    (
      (prescription (unwrap! (map-get? prescriptions { prescription-id: prescription-id }) err-not-found))
      (med-count (get count (get-medication-count prescription-id)))
    )
    (asserts! (is-eq tx-sender (get hospital prescription)) err-unauthorized)
    (asserts! (is-eq (get status prescription) "active") err-invalid-status)
    
    (map-set prescription-medications
      { prescription-id: prescription-id, medication-index: med-count }
      {
        name: name,
        dosage: dosage,
        frequency: frequency,
        duration: duration,
        quantity: quantity,
        instructions: instructions
      }
    )
    
    (map-set prescription-medication-count
      { prescription-id: prescription-id }
      { count: (+ med-count u1) }
    )
    
    (ok med-count)
  )
)

(define-public (fulfill-prescription (prescription-id uint))
  (let
    (
      (prescription (unwrap! (map-get? prescriptions { prescription-id: prescription-id }) err-not-found))
      (pharmacy-data (unwrap! (get-pharmacy-by-principal tx-sender) err-not-verified-pharmacy))
    )
    (asserts! (get verified pharmacy-data) err-not-verified-pharmacy)
    (asserts! (get active pharmacy-data) err-not-verified-pharmacy)
    (asserts! (is-eq (get status prescription) "active") err-already-fulfilled)
    (asserts! (> (get expires-at prescription) block-height) err-expired)
    
    (map-set prescriptions
      { prescription-id: prescription-id }
      (merge prescription {
        status: "fulfilled",
        fulfilled-by: (some tx-sender),
        fulfilled-at: (some block-height)
      })
    )
    
    (ok true)
  )
)

(define-public (cancel-prescription (prescription-id uint))
  (let
    (
      (prescription (unwrap! (map-get? prescriptions { prescription-id: prescription-id }) err-not-found))
    )
    (asserts! 
      (or 
        (is-eq tx-sender (get hospital prescription))
        (is-eq tx-sender (get patient prescription))
      )
      err-unauthorized
    )
    (asserts! (is-eq (get status prescription) "active") err-invalid-status)
    
    (map-set prescriptions
      { prescription-id: prescription-id }
      (merge prescription { status: "cancelled" })
    )
    
    (ok true)
  )
)

;; Admin functions

(define-public (mark-prescription-expired (prescription-id uint))
  (let
    (
      (prescription (unwrap! (map-get? prescriptions { prescription-id: prescription-id }) err-not-found))
    )
    (asserts! (<= (get expires-at prescription) block-height) err-invalid-status)
    (asserts! (is-eq (get status prescription) "active") err-invalid-status)
    
    (map-set prescriptions
      { prescription-id: prescription-id }
      (merge prescription { status: "expired" })
    )
    
    (ok true)
  )
)
