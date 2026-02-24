;; FabricProof
;; Mints tokens for textile batches, providing on-chain manufacturing transparency
;; and cryptographic proof of sustainable sourcing.

;; ============================================================
;; Constants
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)

(define-constant ERR-NOT-OWNER             (err u100))
(define-constant ERR-NOT-AUTHORIZED        (err u101))
(define-constant ERR-BATCH-NOT-FOUND       (err u102))
(define-constant ERR-BATCH-ALREADY-EXISTS  (err u103))
(define-constant ERR-INVALID-PARAMS        (err u104))
(define-constant ERR-TOKEN-NOT-FOUND       (err u105))
(define-constant ERR-NOT-TOKEN-OWNER       (err u106))
(define-constant ERR-AUDITOR-NOT-FOUND     (err u107))
(define-constant ERR-AUDITOR-EXISTS        (err u108))
(define-constant ERR-BATCH-NOT-VERIFIED    (err u109))
(define-constant ERR-BATCH-REVOKED         (err u110))

;; Batch status codes
(define-constant STATUS-PENDING  u0)
(define-constant STATUS-VERIFIED u1)
(define-constant STATUS-REVOKED  u2)

;; ============================================================
;; Data vars
;; ============================================================

(define-data-var last-token-id  uint u0)
(define-data-var last-batch-id  uint u0)
(define-data-var token-base-uri (string-ascii 256) "https://fabricproof.io/meta/")

;; ============================================================
;; Data maps
;; ============================================================

;; Registered third-party sustainability auditors
(define-map auditors
  { auditor: principal }
  { name: (string-ascii 64), active: bool, added-at: uint })

;; Textile batch records
(define-map batches
  { batch-id: uint }
  {
    producer:        principal,
    material:        (string-ascii 64),   ;; e.g. "organic-cotton", "recycled-polyester"
    origin-country:  (string-ascii 32),
    weight-kg:       uint,                ;; batch weight in kilograms
    status:          uint,                ;; STATUS-PENDING / STATUS-VERIFIED / STATUS-REVOKED
    cert-hash:       (buff 32),           ;; SHA-256 of the off-chain certification document
    auditor:         (optional principal),
    audit-notes:     (string-ascii 256),
    created-at:      uint,
    verified-at:     uint,
    token-id:        (optional uint)      ;; minted NFT id, set after mint
  })

;; Reverse lookup: token -> batch
(define-map token-to-batch
  { token-id: uint }
  { batch-id: uint })

;; NFT ownership
(define-map token-owner
  { token-id: uint }
  { owner: principal })

;; Operator approvals (owner -> operator -> approved)
(define-map operator-approvals
  { owner: principal, operator: principal }
  { approved: bool })

;; Transfer history log (token-id + index -> event)
(define-map transfer-log
  { token-id: uint, index: uint }
  { from: principal, to: principal, at-block: uint })

(define-map transfer-count
  { token-id: uint }
  { count: uint })

;; ============================================================
;; SIP-009 NFT trait implementation
;; ============================================================

;; get-last-token-id
(define-read-only (get-last-token-id)
  (ok (var-get last-token-id)))

;; get-token-uri
(define-read-only (get-token-uri (token-id uint))
  (if (is-some (map-get? token-owner { token-id: token-id }))
    (ok (some (concat (var-get token-base-uri)
                      (concat (uint-to-string token-id) ".json"))))
    ERR-TOKEN-NOT-FOUND))

;; get-owner
(define-read-only (get-owner (token-id uint))
  (match (map-get? token-owner { token-id: token-id })
    entry (ok (some (get owner entry)))
    (ok none)))

;; transfer
(define-public (transfer
    (token-id  uint)
    (sender    principal)
    (recipient principal))
  (let ((owner-entry   (unwrap! (map-get? token-owner { token-id: token-id })
                                 ERR-TOKEN-NOT-FOUND))
        (current-owner (get owner owner-entry)))
    (asserts! (is-eq tx-sender sender)       ERR-NOT-AUTHORIZED)
    (asserts! (is-eq current-owner sender)   ERR-NOT-TOKEN-OWNER)
    (asserts! (not (is-eq sender recipient)) ERR-INVALID-PARAMS)
    ;; block transfers on revoked batches
    (let ((batch-id (get batch-id (unwrap! (map-get? token-to-batch { token-id: token-id })
                                            ERR-BATCH-NOT-FOUND)))
          (batch    (unwrap! (map-get? batches { batch-id: batch-id }) ERR-BATCH-NOT-FOUND)))
      (asserts! (not (is-eq (get status batch) STATUS-REVOKED)) ERR-BATCH-REVOKED)
      ;; update ownership
      (map-set token-owner { token-id: token-id } { owner: recipient })
      ;; log transfer
      (let ((cnt (default-to u0 (get count (map-get? transfer-count { token-id: token-id })))))
        (map-set transfer-log
          { token-id: token-id, index: cnt }
          { from: sender, to: recipient, at-block: stacks-block-height })
        (map-set transfer-count { token-id: token-id } { count: (+ cnt u1) }))
      (ok true))))

;; ============================================================
;; Auditor management (contract owner only)
;; ============================================================

(define-public (register-auditor (auditor principal) (name (string-ascii 64)))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-OWNER)
    (asserts! (is-none (map-get? auditors { auditor: auditor })) ERR-AUDITOR-EXISTS)
    (asserts! (> (len name) u0) ERR-INVALID-PARAMS)
    (map-set auditors
      { auditor: auditor }
      { name: name, active: true, added-at: stacks-block-height })
    (ok true)))

(define-public (deactivate-auditor (auditor principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-OWNER)
    (let ((entry (unwrap! (map-get? auditors { auditor: auditor }) ERR-AUDITOR-NOT-FOUND)))
      (map-set auditors
        { auditor: auditor }
        (merge entry { active: false }))
      (ok true))))

(define-read-only (get-auditor (auditor principal))
  (map-get? auditors { auditor: auditor }))

(define-read-only (is-active-auditor (auditor principal))
  (match (map-get? auditors { auditor: auditor })
    entry (get active entry)
    false))

;; ============================================================
;; Batch registration (any producer)
;; ============================================================

(define-public (register-batch
    (material       (string-ascii 64))
    (origin-country (string-ascii 32))
    (weight-kg      uint)
    (cert-hash      (buff 32)))
  (begin
    (asserts! (> (len material) u0)       ERR-INVALID-PARAMS)
    (asserts! (> (len origin-country) u0) ERR-INVALID-PARAMS)
    (asserts! (> weight-kg u0)            ERR-INVALID-PARAMS)
    (let ((new-id (+ (var-get last-batch-id) u1)))
      (var-set last-batch-id new-id)
      (map-set batches
        { batch-id: new-id }
        {
          producer:       tx-sender,
          material:       material,
          origin-country: origin-country,
          weight-kg:      weight-kg,
          status:         STATUS-PENDING,
          cert-hash:      cert-hash,
          auditor:        none,
          audit-notes:    "",
          created-at:     stacks-block-height,
          verified-at:    u0,
          token-id:       none
        })
      (ok new-id))))

;; ============================================================
;; Batch verification (registered auditors only)
;; ============================================================

(define-public (verify-batch (batch-id uint) (notes (string-ascii 256)))
  (begin
    (asserts! (is-active-auditor tx-sender) ERR-NOT-AUTHORIZED)
    (let ((batch (unwrap! (map-get? batches { batch-id: batch-id }) ERR-BATCH-NOT-FOUND)))
      (asserts! (is-eq (get status batch) STATUS-PENDING) ERR-INVALID-PARAMS)
      (map-set batches
        { batch-id: batch-id }
        (merge batch {
          status:      STATUS-VERIFIED,
          auditor:     (some tx-sender),
          audit-notes: notes,
          verified-at: stacks-block-height
        }))
      (ok true))))

;; ============================================================
;; Batch revocation (contract owner or original auditor)
;; ============================================================

(define-public (revoke-batch (batch-id uint))
  (let ((batch (unwrap! (map-get? batches { batch-id: batch-id }) ERR-BATCH-NOT-FOUND)))
    (asserts!
      (or (is-eq tx-sender CONTRACT-OWNER)
          (is-eq (some tx-sender) (get auditor batch)))
      ERR-NOT-AUTHORIZED)
    (asserts! (not (is-eq (get status batch) STATUS-REVOKED)) ERR-BATCH-REVOKED)
    (map-set batches
      { batch-id: batch-id }
      (merge batch { status: STATUS-REVOKED }))
    (ok true)))

;; ============================================================
;; Mint NFT for a verified batch (producer of that batch only)
;; ============================================================

(define-public (mint-batch-token (batch-id uint))
  (let ((batch (unwrap! (map-get? batches { batch-id: batch-id }) ERR-BATCH-NOT-FOUND)))
    ;; only the original producer may mint
    (asserts! (is-eq tx-sender (get producer batch)) ERR-NOT-AUTHORIZED)
    ;; batch must be verified
    (asserts! (is-eq (get status batch) STATUS-VERIFIED) ERR-BATCH-NOT-VERIFIED)
    ;; prevent duplicate mint
    (asserts! (is-none (get token-id batch)) ERR-INVALID-PARAMS)
    (let ((new-token-id (+ (var-get last-token-id) u1)))
      (var-set last-token-id new-token-id)
      ;; record ownership
      (map-set token-owner
        { token-id: new-token-id }
        { owner: tx-sender })
      ;; link token <-> batch
      (map-set token-to-batch
        { token-id: new-token-id }
        { batch-id: batch-id })
      ;; update batch with token reference
      (map-set batches
        { batch-id: batch-id }
        (merge batch { token-id: (some new-token-id) }))
      ;; initialise transfer log
      (map-set transfer-count { token-id: new-token-id } { count: u1 })
      (map-set transfer-log
        { token-id: new-token-id, index: u0 }
        { from: CONTRACT-OWNER, to: tx-sender, at-block: stacks-block-height })
      (ok new-token-id))))

;; ============================================================
;; Operator approvals
;; ============================================================

(define-public (set-approval-for-all (operator principal) (approved bool))
  (begin
    (asserts! (not (is-eq tx-sender operator)) ERR-INVALID-PARAMS)
    (map-set operator-approvals
      { owner: tx-sender, operator: operator }
      { approved: approved })
    (ok true)))

(define-read-only (is-approved-for-all (owner principal) (operator principal))
  (default-to false
    (get approved (map-get? operator-approvals { owner: owner, operator: operator }))))

;; ============================================================
;; Admin helpers
;; ============================================================

(define-public (set-base-uri (new-uri (string-ascii 256)))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-OWNER)
    (asserts! (> (len new-uri) u0) ERR-INVALID-PARAMS)
    (var-set token-base-uri new-uri)
    (ok true)))

;; ============================================================
;; Read-only queries
;; ============================================================

(define-read-only (get-batch (batch-id uint))
  (map-get? batches { batch-id: batch-id }))

(define-read-only (get-batch-by-token (token-id uint))
  (match (map-get? token-to-batch { token-id: token-id })
    entry (map-get? batches { batch-id: (get batch-id entry) })
    none))

(define-read-only (get-token-batch-id (token-id uint))
  (match (map-get? token-to-batch { token-id: token-id })
    entry (ok (get batch-id entry))
    ERR-TOKEN-NOT-FOUND))

(define-read-only (get-transfer-event (token-id uint) (index uint))
  (map-get? transfer-log { token-id: token-id, index: index }))

(define-read-only (get-transfer-count (token-id uint))
  (default-to u0 (get count (map-get? transfer-count { token-id: token-id }))))

(define-read-only (get-last-batch-id)
  (ok (var-get last-batch-id)))

(define-read-only (is-batch-verified (batch-id uint))
  (match (map-get? batches { batch-id: batch-id })
    batch (is-eq (get status batch) STATUS-VERIFIED)
    false))

(define-read-only (is-batch-revoked (batch-id uint))
  (match (map-get? batches { batch-id: batch-id })
    batch (is-eq (get status batch) STATUS-REVOKED)
    false))

;; ============================================================
;; Private helpers
;; ============================================================

;; Convert a uint (0-99) to its ASCII string representation for URI building.
;; Values >= 100 return "X" as a safe fallback.
(define-private (uint-to-string (n uint))
  (if (< n u10)
    (if (is-eq n u0) "0"
    (if (is-eq n u1) "1"
    (if (is-eq n u2) "2"
    (if (is-eq n u3) "3"
    (if (is-eq n u4) "4"
    (if (is-eq n u5) "5"
    (if (is-eq n u6) "6"
    (if (is-eq n u7) "7"
    (if (is-eq n u8) "8"
    "9")))))))))
    (if (< n u100)
      (if (is-eq n u10) "10" (if (is-eq n u11) "11" (if (is-eq n u12) "12"
      (if (is-eq n u13) "13" (if (is-eq n u14) "14" (if (is-eq n u15) "15"
      (if (is-eq n u16) "16" (if (is-eq n u17) "17" (if (is-eq n u18) "18"
      (if (is-eq n u19) "19" (if (is-eq n u20) "20" (if (is-eq n u21) "21"
      (if (is-eq n u22) "22" (if (is-eq n u23) "23" (if (is-eq n u24) "24"
      (if (is-eq n u25) "25" (if (is-eq n u26) "26" (if (is-eq n u27) "27"
      (if (is-eq n u28) "28" (if (is-eq n u29) "29" (if (is-eq n u30) "30"
      (if (is-eq n u31) "31" (if (is-eq n u32) "32" (if (is-eq n u33) "33"
      (if (is-eq n u34) "34" (if (is-eq n u35) "35" (if (is-eq n u36) "36"
      (if (is-eq n u37) "37" (if (is-eq n u38) "38" (if (is-eq n u39) "39"
      (if (is-eq n u40) "40" (if (is-eq n u41) "41" (if (is-eq n u42) "42"
      (if (is-eq n u43) "43" (if (is-eq n u44) "44" (if (is-eq n u45) "45"
      (if (is-eq n u46) "46" (if (is-eq n u47) "47" (if (is-eq n u48) "48"
      (if (is-eq n u49) "49" (if (is-eq n u50) "50" "X"
      )))))))))))))))))))))))))))))))))))))))))
      "X")))
