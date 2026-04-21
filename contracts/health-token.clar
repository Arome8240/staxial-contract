;; Health Token - SIP-010 Fungible Token for Health Management Platform
;; Implements staking, rewards, and role-based access control

;; SIP-010 Trait
(impl-trait 'SP3FBR2AGK5H9QBDH3EEN6DF8EK8JY7RX8QJ5SVTE.sip-010-trait-ft-standard.sip-010-trait)

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-authorized (err u101))
(define-constant err-insufficient-balance (err u102))
(define-constant err-insufficient-stake (err u103))
(define-constant err-no-rewards (err u104))
(define-constant err-exceeds-max-supply (err u105))
(define-constant err-token-paused (err u106))

;; Token Configuration
(define-fungible-token health-token u100000000000000) ;; 100M tokens with 6 decimals
(define-data-var token-name (string-ascii 32) "Health Token")
(define-data-var token-symbol (string-ascii 10) "HLTH")
(define-data-var token-decimals uint u6)
(define-data-var token-uri (optional (string-utf8 256)) none)
(define-data-var is-paused bool false)

;; Staking Configuration
(define-data-var hospital-stake-amount uint u10000000000) ;; 10,000 tokens
(define-data-var total-staked uint u0)

;; Staking Data
(define-map stakes principal uint)
(define-map stake-timestamps principal uint)

;; Rewards Data
(define-map reward-balances principal uint)
(define-data-var reward-pool uint u0)

;; Roles
(define-map admins principal bool)
(define-map minters principal bool)
(define-map hospitals principal bool)

;; Initialize contract owner as admin and minter
(map-set admins contract-owner true)
(map-set minters contract-owner true)

;; SIP-010 Functions

(define-read-only (get-name)
  (ok (var-get token-name))
)

(define-read-only (get-symbol)
  (ok (var-get token-symbol))
)

(define-read-only (get-decimals)
  (ok (var-get token-decimals))
)

(define-read-only (get-balance (account principal))
  (ok (ft-get-balance health-token account))
)

(define-read-only (get-total-supply)
  (ok (ft-get-supply health-token))
)

(define-read-only (get-token-uri)
  (ok (var-get token-uri))
)

(define-public (transfer (amount uint) (sender principal) (recipient principal) (memo (optional (buff 34))))
  (begin
    (asserts! (not (var-get is-paused)) err-token-paused)
    (asserts! (is-eq tx-sender sender) err-not-authorized)
    (try! (ft-transfer? health-token amount sender recipient))
    (match memo to-print (print to-print) 0x)
    (ok true)
  )
)

;; Minting Functions

(define-public (mint (amount uint) (recipient principal))
  (begin
    (asserts! (is-minter tx-sender) err-not-authorized)
    (asserts! (<= (+ (ft-get-supply health-token) amount) u100000000000000) err-exceeds-max-supply)
    (try! (ft-mint? health-token amount recipient))
    (print {event: "mint", amount: amount, recipient: recipient})
    (ok true)
  )
)

;; Burning Functions

(define-public (burn (amount uint))
  (begin
    (asserts! (not (var-get is-paused)) err-token-paused)
    (try! (ft-burn? health-token amount tx-sender))
    (print {event: "burn", amount: amount, burner: tx-sender})
    (ok true)
  )
)

;; Staking Functions

(define-public (stake (amount uint))
  (let
    (
      (current-stake (default-to u0 (map-get? stakes tx-sender)))
      (new-stake (+ current-stake amount))
    )
    (asserts! (not (var-get is-paused)) err-token-paused)
    (asserts! (> amount u0) err-insufficient-balance)
    (try! (ft-transfer? health-token amount tx-sender (as-contract tx-sender)))
    (map-set stakes tx-sender new-stake)
    (map-set stake-timestamps tx-sender block-height)
    (var-set total-staked (+ (var-get total-staked) amount))
    (print {event: "stake", amount: amount, staker: tx-sender, new-total: new-stake})
    (ok true)
  )
)

(define-public (unstake (amount uint))
  (let
    (
      (current-stake (default-to u0 (map-get? stakes tx-sender)))
      (new-stake (- current-stake amount))
    )
    (asserts! (> amount u0) err-insufficient-balance)
    (asserts! (>= current-stake amount) err-insufficient-stake)
    (try! (as-contract (ft-transfer? health-token amount tx-sender sender)))
    (map-set stakes tx-sender new-stake)
    (var-set total-staked (- (var-get total-staked) amount))
    (print {event: "unstake", amount: amount, staker: tx-sender, remaining: new-stake})
    (ok true)
  )
)

(define-read-only (get-staked-balance (account principal))
  (ok (default-to u0 (map-get? stakes account)))
)

(define-read-only (get-stake-timestamp (account principal))
  (ok (default-to u0 (map-get? stake-timestamps account)))
)

(define-read-only (has-hospital-stake (account principal))
  (ok (>= (default-to u0 (map-get? stakes account)) (var-get hospital-stake-amount)))
)

(define-read-only (get-total-staked)
  (ok (var-get total-staked))
)

;; Reward Functions

(define-public (distribute-reward (recipient principal) (amount uint))
  (begin
    (asserts! (is-minter tx-sender) err-not-authorized)
    (asserts! (> amount u0) err-insufficient-balance)
    (let
      (
        (current-rewards (default-to u0 (map-get? reward-balances recipient)))
        (new-rewards (+ current-rewards amount))
      )
      (map-set reward-balances recipient new-rewards)
      (var-set reward-pool (+ (var-get reward-pool) amount))
      (print {event: "reward-distributed", recipient: recipient, amount: amount})
      (ok true)
    )
  )
)

(define-public (claim-rewards)
  (let
    (
      (rewards (default-to u0 (map-get? reward-balances tx-sender)))
    )
    (asserts! (not (var-get is-paused)) err-token-paused)
    (asserts! (> rewards u0) err-no-rewards)
    (asserts! (<= (+ (ft-get-supply health-token) rewards) u100000000000000) err-exceeds-max-supply)
    (try! (ft-mint? health-token rewards tx-sender))
    (map-set reward-balances tx-sender u0)
    (var-set reward-pool (- (var-get reward-pool) rewards))
    (print {event: "rewards-claimed", claimer: tx-sender, amount: rewards})
    (ok true)
  )
)

(define-read-only (get-reward-balance (account principal))
  (ok (default-to u0 (map-get? reward-balances account)))
)

(define-read-only (get-reward-pool)
  (ok (var-get reward-pool))
)

;; Role Management

(define-public (add-admin (admin principal))
  (begin
    (asserts! (is-admin tx-sender) err-not-authorized)
    (map-set admins admin true)
    (print {event: "admin-added", admin: admin})
    (ok true)
  )
)

(define-public (remove-admin (admin principal))
  (begin
    (asserts! (is-admin tx-sender) err-not-authorized)
    (asserts! (not (is-eq admin contract-owner)) err-not-authorized)
    (map-set admins admin false)
    (print {event: "admin-removed", admin: admin})
    (ok true)
  )
)

(define-public (add-minter (minter principal))
  (begin
    (asserts! (is-admin tx-sender) err-not-authorized)
    (map-set minters minter true)
    (print {event: "minter-added", minter: minter})
    (ok true)
  )
)

(define-public (remove-minter (minter principal))
  (begin
    (asserts! (is-admin tx-sender) err-not-authorized)
    (map-set minters minter false)
    (print {event: "minter-removed", minter: minter})
    (ok true)
  )
)

(define-public (grant-hospital-role (hospital principal))
  (begin
    (asserts! (is-admin tx-sender) err-not-authorized)
    (asserts! (unwrap! (has-hospital-stake hospital) err-insufficient-stake) err-insufficient-stake)
    (map-set hospitals hospital true)
    (print {event: "hospital-role-granted", hospital: hospital})
    (ok true)
  )
)

(define-public (revoke-hospital-role (hospital principal))
  (begin
    (asserts! (is-admin tx-sender) err-not-authorized)
    (map-set hospitals hospital false)
    (print {event: "hospital-role-revoked", hospital: hospital})
    (ok true)
  )
)

(define-read-only (is-admin (account principal))
  (default-to false (map-get? admins account))
)

(define-read-only (is-minter (account principal))
  (default-to false (map-get? minters account))
)

(define-read-only (is-hospital (account principal))
  (default-to false (map-get? hospitals account))
)

;; Pause Functions

(define-public (pause)
  (begin
    (asserts! (is-admin tx-sender) err-not-authorized)
    (var-set is-paused true)
    (print {event: "token-paused"})
    (ok true)
  )
)

(define-public (unpause)
  (begin
    (asserts! (is-admin tx-sender) err-not-authorized)
    (var-set is-paused false)
    (print {event: "token-unpaused"})
    (ok true)
  )
)

(define-read-only (get-is-paused)
  (ok (var-get is-paused))
)

;; Configuration Functions

(define-public (set-hospital-stake-amount (amount uint))
  (begin
    (asserts! (is-admin tx-sender) err-not-authorized)
    (var-set hospital-stake-amount amount)
    (print {event: "hospital-stake-updated", amount: amount})
    (ok true)
  )
)

(define-read-only (get-hospital-stake-amount)
  (ok (var-get hospital-stake-amount))
)

(define-public (set-token-uri (uri (string-utf8 256)))
  (begin
    (asserts! (is-admin tx-sender) err-not-authorized)
    (var-set token-uri (some uri))
    (ok true)
  )
)
