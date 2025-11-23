(define-constant ERR_NOT_AUTHORIZED (err u300))
(define-constant ERR_TAG_EXISTS (err u301))
(define-constant ERR_TAG_NOT_FOUND (err u302))
(define-constant ERR_DUPLICATE_TAG_NAME (err u303))
(define-constant ERR_TAG_INACTIVE (err u304))
(define-constant ERR_TAG_ALREADY_ASSIGNED (err u305))
(define-constant ERR_TAG_NOT_ASSIGNED (err u306))
(define-constant ERR_INVALID_TAG_NAME (err u307))
(define-constant ERR_DISPUTE_NOT_FOUND (err u308))

(define-data-var tag-counter uint u0)
(define-data-var active-tag-count uint u0)

(define-map tags
    uint
    {
        name: (string-ascii 50),
        description: (string-ascii 200),
        created-by: principal,
        created-at: uint,
        is-active: bool,
    }
)

(define-map tag-by-name
    (string-ascii 50)
    uint
)

(define-map dispute-tags
    {
        dispute-id: uint,
        tag-id: uint,
    }
    {
        assigned-by: principal,
        assigned-at: uint,
    }
)

(define-private (dispute-exists (dispute-id uint))
    (is-some (contract-call? .Dispute-Resolution-DAO get-dispute dispute-id))
)

(define-private (is-authorized (dispute-id uint) (user principal))
    (match (contract-call? .Dispute-Resolution-DAO get-dispute dispute-id)
        dispute (or
            (is-eq user (get plaintiff dispute))
            (is-eq user (get defendant dispute))
            (is-eq (some user) (get arbitrator dispute))
        )
        false
    )
)

(define-public (create-tag
        (name (string-ascii 50))
        (description (string-ascii 200))
    )
    (let (
            (tag-id (+ (var-get tag-counter) u1))
            (name-exists (is-some (map-get? tag-by-name name)))
        )
        (asserts! (> (len name) u0) ERR_INVALID_TAG_NAME)
        (asserts! (not name-exists) ERR_DUPLICATE_TAG_NAME)
        (map-set tags tag-id {
            name: name,
            description: description,
            created-by: tx-sender,
            created-at: burn-block-height,
            is-active: true,
        })
        (map-set tag-by-name name tag-id)
        (var-set tag-counter tag-id)
        (var-set active-tag-count (+ (var-get active-tag-count) u1))
        (ok tag-id)
    )
)

(define-public (toggle-tag (tag-id uint))
    (let (
            (tag (unwrap! (map-get? tags tag-id) ERR_TAG_NOT_FOUND))
        )
        (asserts! (is-eq tx-sender (get created-by tag)) ERR_NOT_AUTHORIZED)
        (let (
                (new-active-status (not (get is-active tag)))
            )
            (map-set tags tag-id (merge tag { is-active: new-active-status }))
            (if new-active-status
                (var-set active-tag-count (+ (var-get active-tag-count) u1))
                (var-set active-tag-count (- (var-get active-tag-count) u1))
            )
            (ok new-active-status)
        )
    )
)

(define-public (assign-tag
        (dispute-id uint)
        (tag-id uint)
    )
    (let (
            (tag (unwrap! (map-get? tags tag-id) ERR_TAG_NOT_FOUND))
            (already-assigned (is-some (map-get? dispute-tags {
                dispute-id: dispute-id,
                tag-id: tag-id,
            })))
        )
        (asserts! (dispute-exists dispute-id) ERR_DISPUTE_NOT_FOUND)
        (asserts! (is-authorized dispute-id tx-sender) ERR_NOT_AUTHORIZED)
        (asserts! (get is-active tag) ERR_TAG_INACTIVE)
        (asserts! (not already-assigned) ERR_TAG_ALREADY_ASSIGNED)
        (map-set dispute-tags {
            dispute-id: dispute-id,
            tag-id: tag-id,
        } {
            assigned-by: tx-sender,
            assigned-at: burn-block-height,
        })
        (ok true)
    )
)

(define-public (remove-tag
        (dispute-id uint)
        (tag-id uint)
    )
    (let (
            (tag-assignment (unwrap! (map-get? dispute-tags {
                dispute-id: dispute-id,
                tag-id: tag-id,
            }) ERR_TAG_NOT_ASSIGNED))
        )
        (asserts! (dispute-exists dispute-id) ERR_DISPUTE_NOT_FOUND)
        (asserts! (is-authorized dispute-id tx-sender) ERR_NOT_AUTHORIZED)
        (map-delete dispute-tags {
            dispute-id: dispute-id,
            tag-id: tag-id,
        })
        (ok true)
    )
)

(define-read-only (get-tag (tag-id uint))
    (map-get? tags tag-id)
)

(define-read-only (get-tag-id-by-name (name (string-ascii 50)))
    (map-get? tag-by-name name)
)

(define-read-only (is-tag-assigned
        (dispute-id uint)
        (tag-id uint)
    )
    (is-some (map-get? dispute-tags {
        dispute-id: dispute-id,
        tag-id: tag-id,
    }))
)

(define-read-only (get-disputes-count-by-tag (tag-id uint))
    (if (is-some (map-get? tags tag-id))
        (+ 
            (if (is-tag-assigned u1 tag-id) u1 u0)
            (if (is-tag-assigned u2 tag-id) u1 u0)
            (if (is-tag-assigned u3 tag-id) u1 u0)
            (if (is-tag-assigned u4 tag-id) u1 u0)
            (if (is-tag-assigned u5 tag-id) u1 u0)
        )
        u0
    )
)

(define-read-only (get-stats)
    {
        total-tags: (var-get tag-counter),
        active-tags: (var-get active-tag-count),
        current-block: burn-block-height,
    }
)
