;; Patient Records Contract
;; Manages patient medical records with access control and consent management

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-input (err u104))
(define-constant err-no-access (err u105))
(define-constant err-access-expired (err u106))

;; Data Variables
(define-data-var emergency-access-enabled bool false)

;; Data Maps

;; Patient registration
(define-map patients
  principal
  {
    registered: bool,
    registration-date: uint,
    emergency-contact: (optional principal)
  }
)

;; Medical records storage (IPFS hash references)
(define-map medical-records
  { patient: principal, record-id: uint }
  {
    ipfs-hash: (string-ascii 64),
    record-type: (string-ascii 50),
    created-at: uint,
    created-by: principal,
    encrypted: bool,
    metadata: (string-utf8 256)
  }
)

(define-map patient-record-count
  principal
  uint
)

;; Access control: which hospitals have access to which patient records
(define-map record-access
  { patient: principal, hospital: principal }
  {
    granted: bool,
    granted-at: uint,
    expires-at: (optional uint),
    access-level: (string-ascii 20), ;; "read", "write", "full"
    specific-records: (optional (list 10 uint)) ;; Optional: specific record IDs
  }
)

;; Access audit trail
(define-map access-logs
  { patient: principal, log-id: uint }
  {
    accessor: principal,
    record-id: uint,
    action: (string-ascii 20),
    timestamp: uint,
    ip-hash: (optional (string-ascii 64))
  }
)

(define-map patient-log-count
  principal
  uint
)

;; Emergency access requests
(define-map emergency-access-requests
  { patient: principal, request-id: uint }
  {
    requester: principal,
    reason: (string-utf8 256),
    requested-at: uint,
    approved: bool,
    approved-by: (optional principal)
  }
)

(define-map patient-emergency-request-count
  principal
  uint
)

;; Read-only functions

(define-read-only (get-patient (patient principal))
  (map-get? patients patient)
)

(define-read-only (get-medical-record (patient principal) (record-id uint))
  (map-get? medical-records { patient: patient, record-id: record-id })
)

(define-read-only (get-record-count (patient principal))
  (default-to u0 (map-get? patient-record-count patient))
)

(define-read-only (has-access (patient principal) (hospital principal))
  (match (map-get? record-access { patient: patient, hospital: hospital })
    access-info 
      (if (get granted access-info)
        (match (get expires-at access-info)
          expiry (< block-height expiry)
          true
        )
        false
      )
    false
  )
)

(define-read-only (get-access-info (patient principal) (hospital principal))
  (map-get? record-access { patient: patient, hospital: hospital })
)

(define-read-only (is-patient-registered (patient principal))
  (match (map-get? patients patient)
    patient-info (get registered patient-info)
    false
  )
)

(define-read-only (get-log-count (patient principal))
  (default-to u0 (map-get? patient-log-count patient))
)

(define-read-only (get-access-log (patient principal) (log-id uint))
  (map-get? access-logs { patient: patient, log-id: log-id })
)

(define-read-only (is-emergency-access-enabled)
  (var-get emergency-access-enabled)
)

(define-read-only (get-emergency-request (patient principal) (request-id uint))
  (map-get? emergency-access-requests { patient: patient, request-id: request-id })
)

(define-read-only (get-emergency-request-count (patient principal))
  (default-to u0 (map-get? patient-emergency-request-count patient))
)

;; Public functions

;; Register a new patient
(define-public (register-patient (emergency-contact (optional principal)))
  (let
    (
      (caller tx-sender)
    )
    (asserts! (is-none (map-get? patients caller)) err-already-exists)
    (ok (map-set patients caller {
      registered: true,
      registration-date: block-height,
      emergency-contact: emergency-contact
    }))
  )
)

;; Update emergency contact
(define-public (update-emergency-contact (new-contact (optional principal)))
  (let
    (
      (caller tx-sender)
      (patient-data (unwrap! (map-get? patients caller) err-not-found))
    )
    (ok (map-set patients caller
      (merge patient-data { emergency-contact: new-contact })
    ))
  )
)

;; Add a medical record
(define-public (add-medical-record 
  (ipfs-hash (string-ascii 64))
  (record-type (string-ascii 50))
  (encrypted bool)
  (metadata (string-utf8 256))
)
  (let
    (
      (caller tx-sender)
      (current-count (get-record-count caller))
      (new-record-id (+ current-count u1))
    )
    (asserts! (is-patient-registered caller) err-not-found)
    (asserts! (> (len ipfs-hash) u0) err-invalid-input)
    
    (map-set medical-records
      { patient: caller, record-id: new-record-id }
      {
        ipfs-hash: ipfs-hash,
        record-type: record-type,
        created-at: block-height,
        created-by: caller,
        encrypted: encrypted,
        metadata: metadata
      }
    )
    
    (map-set patient-record-count caller new-record-id)
    
    (try! (log-access caller caller new-record-id "create" none))
    
    (print {
      event: "record-added",
      patient: caller,
      record-id: new-record-id,
      record-type: record-type
    })
    
    (ok new-record-id)
  )
)

;; Hospital adds record for patient (requires access)
(define-public (add-record-for-patient
  (patient principal)
  (ipfs-hash (string-ascii 64))
  (record-type (string-ascii 50))
  (encrypted bool)
  (metadata (string-utf8 256))
)
  (let
    (
      (caller tx-sender)
      (current-count (get-record-count patient))
      (new-record-id (+ current-count u1))
    )
    (asserts! (is-patient-registered patient) err-not-found)
    (asserts! (has-access patient caller) err-no-access)
    (asserts! (> (len ipfs-hash) u0) err-invalid-input)
    
    (map-set medical-records
      { patient: patient, record-id: new-record-id }
      {
        ipfs-hash: ipfs-hash,
        record-type: record-type,
        created-at: block-height,
        created-by: caller,
        encrypted: encrypted,
        metadata: metadata
      }
    )
    
    (map-set patient-record-count patient new-record-id)
    
    (try! (log-access patient caller new-record-id "create" none))
    
    (print {
      event: "record-added-by-hospital",
      patient: patient,
      hospital: caller,
      record-id: new-record-id,
      record-type: record-type
    })
    
    (ok new-record-id)
  )
)

;; Grant access to a hospital
(define-public (grant-access 
  (hospital principal)
  (access-level (string-ascii 20))
  (expires-at (optional uint))
  (specific-records (optional (list 10 uint)))
)
  (let
    (
      (caller tx-sender)
    )
    (asserts! (is-patient-registered caller) err-not-found)
    
    (map-set record-access
      { patient: caller, hospital: hospital }
      {
        granted: true,
        granted-at: block-height,
        expires-at: expires-at,
        access-level: access-level,
        specific-records: specific-records
      }
    )
    
    (print {
      event: "access-granted",
      patient: caller,
      hospital: hospital,
      access-level: access-level
    })
    
    (ok true)
  )
)

;; Revoke access from a hospital
(define-public (revoke-access (hospital principal))
  (let
    (
      (caller tx-sender)
      (access-info (unwrap! (map-get? record-access { patient: caller, hospital: hospital }) err-not-found))
    )
    (map-set record-access
      { patient: caller, hospital: hospital }
      (merge access-info { granted: false })
    )
    
    (print {
      event: "access-revoked",
      patient: caller,
      hospital: hospital
    })
    
    (ok true)
  )
)

;; Access a medical record (with permission check)
(define-public (access-record (patient principal) (record-id uint))
  (let
    (
      (caller tx-sender)
      (record (unwrap! (map-get? medical-records { patient: patient, record-id: record-id }) err-not-found))
    )
    ;; Check if caller is the patient or has access
    (asserts! 
      (or 
        (is-eq caller patient)
        (has-access patient caller)
        (var-get emergency-access-enabled)
      )
      err-no-access
    )
    
    (try! (log-access patient caller record-id "read" none))
    
    (print {
      event: "record-accessed",
      patient: patient,
      accessor: caller,
      record-id: record-id
    })
    
    (ok record)
  )
)

;; Request emergency access
(define-public (request-emergency-access (patient principal) (reason (string-utf8 256)))
  (let
    (
      (caller tx-sender)
      (current-count (get-emergency-request-count patient))
      (new-request-id (+ current-count u1))
    )
    (asserts! (is-patient-registered patient) err-not-found)
    
    (map-set emergency-access-requests
      { patient: patient, request-id: new-request-id }
      {
        requester: caller,
        reason: reason,
        requested-at: block-height,
        approved: false,
        approved-by: none
      }
    )
    
    (map-set patient-emergency-request-count patient new-request-id)
    
    (print {
      event: "emergency-access-requested",
      patient: patient,
      requester: caller,
      request-id: new-request-id
    })
    
    (ok new-request-id)
  )
)

;; Approve emergency access request (patient or emergency contact)
(define-public (approve-emergency-access (patient principal) (request-id uint))
  (let
    (
      (caller tx-sender)
      (patient-data (unwrap! (map-get? patients patient) err-not-found))
      (request (unwrap! (map-get? emergency-access-requests { patient: patient, request-id: request-id }) err-not-found))
    )
    ;; Only patient or emergency contact can approve
    (asserts! 
      (or 
        (is-eq caller patient)
        (is-eq (some caller) (get emergency-contact patient-data))
      )
      err-unauthorized
    )
    
    (map-set emergency-access-requests
      { patient: patient, request-id: request-id }
      (merge request {
        approved: true,
        approved-by: (some caller)
      })
    )
    
    ;; Grant temporary access to requester
    (try! (grant-access (get requester request) "read" (some (+ block-height u144)) none))
    
    (print {
      event: "emergency-access-approved",
      patient: patient,
      request-id: request-id,
      approved-by: caller
    })
    
    (ok true)
  )
)

;; Private functions

(define-private (log-access 
  (patient principal) 
  (accessor principal) 
  (record-id uint) 
  (action (string-ascii 20))
  (ip-hash (optional (string-ascii 64)))
)
  (let
    (
      (current-log-count (get-log-count patient))
      (new-log-id (+ current-log-count u1))
    )
    (map-set access-logs
      { patient: patient, log-id: new-log-id }
      {
        accessor: accessor,
        record-id: record-id,
        action: action,
        timestamp: block-height,
        ip-hash: ip-hash
      }
    )
    (map-set patient-log-count patient new-log-id)
    (ok true)
  )
)

;; Admin functions

(define-public (toggle-emergency-access)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set emergency-access-enabled (not (var-get emergency-access-enabled)))
    (print {
      event: "emergency-access-toggled",
      enabled: (var-get emergency-access-enabled)
    })
    (ok (var-get emergency-access-enabled))
  )
)

(define-public (enable-emergency-access)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set emergency-access-enabled true)
    (print { event: "emergency-access-enabled" })
    (ok true)
  )
)

(define-public (disable-emergency-access)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set emergency-access-enabled false)
    (print { event: "emergency-access-disabled" })
    (ok true)
  )
)
