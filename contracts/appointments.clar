;; Appointments Contract
;; Manages appointment booking, payments, and consultation tracking

;; Traits
(use-trait ft-trait 'SP3FBR2AGK5H9QBDH3EEN6DF8EK8JY7RX8QJ5SVTE.sip-010-trait-ft-standard.sip-010-trait)

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-authorized (err u101))
(define-constant err-not-found (err u102))
(define-constant err-invalid-status (err u103))
(define-constant err-already-exists (err u104))
(define-constant err-invalid-time (err u105))
(define-constant err-payment-failed (err u106))
(define-constant err-refund-failed (err u107))
(define-constant err-hospital-not-active (err u108))
(define-constant err-too-late-to-cancel (err u109))

;; Appointment Status
(define-constant STATUS-PENDING u0)
(define-constant STATUS-CONFIRMED u1)
(define-constant STATUS-COMPLETED u2)
(define-constant STATUS-CANCELLED u3)
(define-constant STATUS-NO-SHOW u4)

;; Data Variables
(define-data-var appointment-counter uint u0)
(define-data-var platform-fee-percentage uint u5) ;; 5% platform fee
(define-data-var cancellation-window uint u144) ;; ~1 day in blocks
(define-data-var health-token-contract principal .health-token)
(define-data-var hospital-registry-contract principal .hospital-registry)

;; Appointment Data
(define-map appointments
  uint ;; appointment-id
  {
    patient: principal,
    hospital: principal,
    doctor: (optional principal),
    appointment-date: uint,
    appointment-time: (string-ascii 10), ;; "HH:MM" format
    consultation-fee: uint,
    platform-fee: uint,
    total-amount: uint,
    status: uint,
    created-at: uint,
    confirmed-at: (optional uint),
    completed-at: (optional uint),
    cancelled-at: (optional uint),
    cancellation-reason: (optional (string-utf8 256)),
    notes: (optional (string-utf8 500))
  }
)

;; Patient appointments index
(define-map patient-appointments
  { patient: principal, index: uint }
  uint ;; appointment-id
)

(define-map patient-appointment-count
  principal
  uint
)

;; Hospital appointments index
(define-map hospital-appointments
  { hospital: principal, index: uint }
  uint ;; appointment-id
)

(define-map hospital-appointment-count
  principal
  uint
)

;; Doctor assignments
(define-map hospital-doctors
  { hospital: principal, doctor: principal }
  {
    active: bool,
    specialization: (string-utf8 100),
    added-at: uint
  }
)

;; Consultation fees by hospital
(define-map hospital-consultation-fees
  principal
  uint
)

;; Payment tracking
(define-map appointment-payments
  uint ;; appointment-id
  {
    paid: bool,
    paid-at: (optional uint),
    refunded: bool,
    refunded-at: (optional uint),
    refund-amount: uint
  }
)

;; Dispute tracking
(define-map appointment-disputes
  uint ;; appointment-id
  {
    raised-by: principal,
    reason: (string-utf8 500),
    raised-at: uint,
    resolved: bool,
    resolution: (optional (string-utf8 500))
  }
)

;; Read-only functions

(define-read-only (get-appointment (appointment-id uint))
  (map-get? appointments appointment-id)
)

(define-read-only (get-appointment-payment (appointment-id uint))
  (map-get? appointment-payments appointment-id)
)

(define-read-only (get-patient-appointment-count (patient principal))
  (default-to u0 (map-get? patient-appointment-count patient))
)

(define-read-only (get-patient-appointment-id (patient principal) (index uint))
  (map-get? patient-appointments { patient: patient, index: index })
)

(define-read-only (get-hospital-appointment-count (hospital principal))
  (default-to u0 (map-get? hospital-appointment-count hospital))
)

(define-read-only (get-hospital-appointment-id (hospital principal) (index uint))
  (map-get? hospital-appointments { hospital: hospital, index: index })
)

(define-read-only (get-hospital-consultation-fee (hospital principal))
  (default-to u0 (map-get? hospital-consultation-fees hospital))
)

(define-read-only (is-doctor-active (hospital principal) (doctor principal))
  (match (map-get? hospital-doctors { hospital: hospital, doctor: doctor })
    doctor-info (get active doctor-info)
    false
  )
)

(define-read-only (get-doctor-info (hospital principal) (doctor principal))
  (map-get? hospital-doctors { hospital: hospital, doctor: doctor })
)

(define-read-only (get-appointment-dispute (appointment-id uint))
  (map-get? appointment-disputes appointment-id)
)

(define-read-only (get-platform-fee-percentage)
  (var-get platform-fee-percentage)
)

(define-read-only (get-cancellation-window)
  (var-get cancellation-window)
)

(define-read-only (calculate-fees (consultation-fee uint))
  (let
    (
      (platform-fee (/ (* consultation-fee (var-get platform-fee-percentage)) u100))
      (total (+ consultation-fee platform-fee))
    )
    {
      consultation-fee: consultation-fee,
      platform-fee: platform-fee,
      total-amount: total
    }
  )
)

;; Public functions

;; Set consultation fee (hospital only)
(define-public (set-consultation-fee (fee uint))
  (begin
    ;; TODO: Verify hospital is active via hospital-registry
    (map-set hospital-consultation-fees tx-sender fee)
    (print {
      event: "consultation-fee-set",
      hospital: tx-sender,
      fee: fee
    })
    (ok true)
  )
)

;; Add doctor to hospital (hospital only)
(define-public (add-doctor 
  (doctor principal)
  (specialization (string-utf8 100))
)
  (begin
    ;; TODO: Verify hospital is active
    (map-set hospital-doctors
      { hospital: tx-sender, doctor: doctor }
      {
        active: true,
        specialization: specialization,
        added-at: block-height
      }
    )
    (print {
      event: "doctor-added",
      hospital: tx-sender,
      doctor: doctor,
      specialization: specialization
    })
    (ok true)
  )
)

;; Remove doctor from hospital (hospital only)
(define-public (remove-doctor (doctor principal))
  (let
    (
      (doctor-info (unwrap! (map-get? hospital-doctors { hospital: tx-sender, doctor: doctor }) err-not-found))
    )
    (map-set hospital-doctors
      { hospital: tx-sender, doctor: doctor }
      (merge doctor-info { active: false })
    )
    (print {
      event: "doctor-removed",
      hospital: tx-sender,
      doctor: doctor
    })
    (ok true)
  )
)

;; Book an appointment
(define-public (book-appointment
  (hospital principal)
  (doctor (optional principal))
  (appointment-date uint)
  (appointment-time (string-ascii 10))
  (notes (optional (string-utf8 500)))
  (token-contract <ft-trait>)
)
  (let
    (
      (caller tx-sender)
      (consultation-fee (get-hospital-consultation-fee hospital))
      (fees (calculate-fees consultation-fee))
      (appointment-id (+ (var-get appointment-counter) u1))
      (patient-count (get-patient-appointment-count caller))
      (patient-index (+ patient-count u1))
      (hospital-count (get-hospital-appointment-count hospital))
      (hospital-index (+ hospital-count u1))
    )
    ;; Validations
    (asserts! (> consultation-fee u0) err-invalid-status)
    (asserts! (> appointment-date block-height) err-invalid-time)
    
    ;; Verify doctor if specified
    (match doctor
      doc (asserts! (is-doctor-active hospital doc) err-not-authorized)
      true
    )
    
    ;; Transfer payment
    (try! (contract-call? token-contract transfer 
      (get total-amount fees)
      caller
      (as-contract tx-sender)
      none
    ))
    
    ;; Create appointment
    (map-set appointments appointment-id {
      patient: caller,
      hospital: hospital,
      doctor: doctor,
      appointment-date: appointment-date,
      appointment-time: appointment-time,
      consultation-fee: (get consultation-fee fees),
      platform-fee: (get platform-fee fees),
      total-amount: (get total-amount fees),
      status: STATUS-PENDING,
      created-at: block-height,
      confirmed-at: none,
      completed-at: none,
      cancelled-at: none,
      cancellation-reason: none,
      notes: notes
    })
    
    ;; Track payment
    (map-set appointment-payments appointment-id {
      paid: true,
      paid-at: (some block-height),
      refunded: false,
      refunded-at: none,
      refund-amount: u0
    })
    
    ;; Index appointment
    (map-set patient-appointments { patient: caller, index: patient-index } appointment-id)
    (map-set patient-appointment-count caller patient-index)
    (map-set hospital-appointments { hospital: hospital, index: hospital-index } appointment-id)
    (map-set hospital-appointment-count hospital hospital-index)
    
    (var-set appointment-counter appointment-id)
    
    (print {
      event: "appointment-booked",
      appointment-id: appointment-id,
      patient: caller,
      hospital: hospital,
      appointment-date: appointment-date,
      total-amount: (get total-amount fees)
    })
    
    (ok appointment-id)
  )
)

;; Confirm appointment (hospital only)
(define-public (confirm-appointment (appointment-id uint))
  (let
    (
      (appointment (unwrap! (map-get? appointments appointment-id) err-not-found))
    )
    (asserts! (is-eq tx-sender (get hospital appointment)) err-not-authorized)
    (asserts! (is-eq (get status appointment) STATUS-PENDING) err-invalid-status)
    
    (map-set appointments appointment-id
      (merge appointment {
        status: STATUS-CONFIRMED,
        confirmed-at: (some block-height)
      })
    )
    
    (print {
      event: "appointment-confirmed",
      appointment-id: appointment-id,
      hospital: tx-sender
    })
    
    (ok true)
  )
)

;; Complete appointment (hospital only)
(define-public (complete-appointment 
  (appointment-id uint)
  (token-contract <ft-trait>)
)
  (let
    (
      (appointment (unwrap! (map-get? appointments appointment-id) err-not-found))
      (consultation-fee (get consultation-fee appointment))
      (platform-fee (get platform-fee appointment))
    )
    (asserts! (is-eq tx-sender (get hospital appointment)) err-not-authorized)
    (asserts! (is-eq (get status appointment) STATUS-CONFIRMED) err-invalid-status)
    
    ;; Transfer consultation fee to hospital
    (try! (as-contract (contract-call? token-contract transfer
      consultation-fee
      tx-sender
      (get hospital appointment)
      none
    )))
    
    ;; Transfer platform fee to contract owner
    (try! (as-contract (contract-call? token-contract transfer
      platform-fee
      tx-sender
      contract-owner
      none
    )))
    
    (map-set appointments appointment-id
      (merge appointment {
        status: STATUS-COMPLETED,
        completed-at: (some block-height)
      })
    )
    
    ;; TODO: Increment hospital completed appointments in registry
    
    (print {
      event: "appointment-completed",
      appointment-id: appointment-id,
      hospital: tx-sender,
      patient: (get patient appointment)
    })
    
    (ok true)
  )
)

;; Cancel appointment
(define-public (cancel-appointment 
  (appointment-id uint)
  (reason (string-utf8 256))
  (token-contract <ft-trait>)
)
  (let
    (
      (appointment (unwrap! (map-get? appointments appointment-id))
      (caller tx-sender)
      (is-patient (is-eq caller (get patient appointment)))
      (is-hospital (is-eq caller (get hospital appointment)))
      (blocks-until-appointment (- (get appointment-date appointment) block-height))
      (can-cancel (or is-hospital (>= blocks-until-appointment (var-get cancellation-window))))
      (refund-amount (if is-patient
        (if (>= blocks-until-appointment (var-get cancellation-window))
          (get total-amount appointment)
          u0
        )
        (get total-amount appointment)
      ))
    )
    (asserts! (or is-patient is-hospital) err-not-authorized)
    (asserts! (or (is-eq (get status appointment) STATUS-PENDING)
                  (is-eq (get status appointment) STATUS-CONFIRMED))
              err-invalid-status)
    (asserts! can-cancel err-too-late-to-cancel)
    
    ;; Process refund if applicable
    (if (> refund-amount u0)
      (begin
        (try! (as-contract (contract-call? token-contract transfer
          refund-amount
          tx-sender
          (get patient appointment)
          none
        )))
        (map-set appointment-payments appointment-id
          (merge (unwrap-panic (map-get? appointment-payments appointment-id)) {
            refunded: true,
            refunded-at: (some block-height),
            refund-amount: refund-amount
          })
        )
      )
      true
    )
    
    (map-set appointments appointment-id
      (merge appointment {
        status: STATUS-CANCELLED,
        cancelled-at: (some block-height),
        cancellation-reason: (some reason)
      })
    )
    
    (print {
      event: "appointment-cancelled",
      appointment-id: appointment-id,
      cancelled-by: caller,
      refund-amount: refund-amount,
      reason: reason
    })
    
    (ok true)
  )
)

;; Mark as no-show (hospital only)
(define-public (mark-no-show (appointment-id uint))
  (let
    (
      (appointment (unwrap! (map-get? appointments appointment-id) err-not-found))
    )
    (asserts! (is-eq tx-sender (get hospital appointment)) err-not-authorized)
    (asserts! (is-eq (get status appointment) STATUS-CONFIRMED) err-invalid-status)
    (asserts! (>= block-height (get appointment-date appointment)) err-invalid-time)
    
    (map-set appointments appointment-id
      (merge appointment { status: STATUS-NO-SHOW })
    )
    
    (print {
      event: "appointment-no-show",
      appointment-id: appointment-id,
      patient: (get patient appointment)
    })
    
    (ok true)
  )
)

;; Raise dispute
(define-public (raise-dispute 
  (appointment-id uint)
  (reason (string-utf8 500))
)
  (let
    (
      (appointment (unwrap! (map-get? appointments appointment-id) err-not-found))
      (caller tx-sender)
    )
    (asserts! (or (is-eq caller (get patient appointment))
                  (is-eq caller (get hospital appointment)))
              err-not-authorized)
    (asserts! (is-none (map-get? appointment-disputes appointment-id)) err-already-exists)
    
    (map-set appointment-disputes appointment-id {
      raised-by: caller,
      reason: reason,
      raised-at: block-height,
      resolved: false,
      resolution: none
    })
    
    (print {
      event: "dispute-raised",
      appointment-id: appointment-id,
      raised-by: caller
    })
    
    (ok true)
  )
)

;; Resolve dispute (admin only)
(define-public (resolve-dispute 
  (appointment-id uint)
  (resolution (string-utf8 500))
)
  (let
    (
      (dispute (unwrap! (map-get? appointment-disputes appointment-id) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set appointment-disputes appointment-id
      (merge dispute {
        resolved: true,
        resolution: (some resolution)
      })
    )
    
    (print {
      event: "dispute-resolved",
      appointment-id: appointment-id
    })
    
    (ok true)
  )
)

;; Admin functions

(define-public (update-platform-fee (new-percentage uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= new-percentage u20) err-invalid-status) ;; Max 20%
    (var-set platform-fee-percentage new-percentage)
    (print { event: "platform-fee-updated", percentage: new-percentage })
    (ok true)
  )
)

(define-public (update-cancellation-window (new-window uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set cancellation-window new-window)
    (print { event: "cancellation-window-updated", blocks: new-window })
    (ok true)
  )
)

(define-public (withdraw-platform-fees 
  (amount uint)
  (recipient principal)
  (token-contract <ft-trait>)
)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (try! (as-contract (contract-call? token-contract transfer
      amount
      tx-sender
      recipient
      none
    )))
    (print { event: "platform-fees-withdrawn", amount: amount, recipient: recipient })
    (ok true)
  )
)
