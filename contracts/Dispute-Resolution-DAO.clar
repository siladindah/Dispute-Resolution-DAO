(define-constant ERR_NOT_AUTHORIZED (err u100))
(define-constant ERR_DISPUTE_NOT_FOUND (err u101))
(define-constant ERR_DISPUTE_ALREADY_RESOLVED (err u102))
(define-constant ERR_INVALID_AMOUNT (err u103))
(define-constant ERR_ALREADY_VOTED (err u104))
(define-constant ERR_VOTING_PERIOD_ENDED (err u105))
(define-constant ERR_VOTING_PERIOD_ACTIVE (err u106))
(define-constant ERR_INSUFFICIENT_STAKE (err u107))
(define-constant ERR_NOT_ARBITRATOR (err u108))
(define-constant ERR_DISPUTE_LOCKED (err u109))
(define-constant ERR_ALREADY_ARBITRATOR (err u110))
(define-constant ERR_TEMPLATE_NOT_FOUND (err u111))
(define-constant ERR_TEMPLATE_INACTIVE (err u112))
(define-constant ERR_INVALID_TEMPLATE_DATA (err u113))
(define-constant ERR_BATCH_TOO_LARGE (err u114))

(define-constant VOTING_PERIOD u144)
(define-constant MIN_STAKE u1000000)
(define-constant ARBITRATOR_STAKE u5000000)
(define-constant MAX_ARBITRATORS u20)
(define-constant QUICK_SETTLEMENT_THRESHOLD u500000)
(define-constant MIN_REPUTATION_FOR_QUICK_SETTLEMENT u200)
(define-constant QUICK_SETTLEMENT_FEE_PERCENT u5)

(define-data-var dispute-counter uint u0)
(define-data-var total-arbitrators uint u0)
(define-data-var dao-treasury uint u0)
(define-data-var quick-settlements-counter uint u0)
(define-data-var template-counter uint u0)

(define-map disputes
    uint
    {
        plaintiff: principal,
        defendant: principal,
        arbitrator: (optional principal),
        amount: uint,
        description: (string-ascii 500),
        status: (string-ascii 30),
        created-at: uint,
        voting-end: uint,
        plaintiff-evidence: (string-ascii 1000),
        defendant-evidence: (string-ascii 1000),
        resolution: (string-ascii 1000),
        votes-for-plaintiff: uint,
        votes-for-defendant: uint,
        total-votes: uint,
    }
)

(define-map votes
    {
        dispute-id: uint,
        voter: principal,
    }
    {
        vote: bool,
        stake: uint,
    }
)

(define-map arbitrators
    principal
    {
        stake: uint,
        reputation: uint,
        active-disputes: uint,
        total-resolved: uint,
    }
)

(define-map user-stakes
    principal
    uint
)

(define-map dispute-stakes
    {
        dispute-id: uint,
        user: principal,
    }
    uint
)

(define-map quick-settlements
    uint
    {
        arbitrator: principal,
        settled-at: uint,
        fee-collected: uint,
    }
)

(define-map dispute-templates
    uint
    {
        name: (string-ascii 100),
        category: (string-ascii 50),
        description: (string-ascii 500),
        min-amount: uint,
        max-amount: uint,
        required-evidence-fields: (string-ascii 200),
        auto-arbitration-eligible: bool,
        created-by: principal,
        created-at: uint,
        is-active: bool,
        usage-count: uint,
    }
)

(define-map template-categories
    (string-ascii 50)
    {
        total-templates: uint,
        active-templates: uint,
    }
)

(define-private (get-dispute-or-fail (dispute-id uint))
    (ok (unwrap! (map-get? disputes dispute-id) ERR_DISPUTE_NOT_FOUND))
)

(define-private (is-voting-active (dispute {
    plaintiff: principal,
    defendant: principal,
    arbitrator: (optional principal),
    amount: uint,
    description: (string-ascii 500),
    status: (string-ascii 30),
    created-at: uint,
    voting-end: uint,
    plaintiff-evidence: (string-ascii 1000),
    defendant-evidence: (string-ascii 1000),
    resolution: (string-ascii 1000),
    votes-for-plaintiff: uint,
    votes-for-defendant: uint,
    total-votes: uint,
}))
    (< burn-block-height (get voting-end dispute))
)

(define-private (calculate-voting-power (user principal))
    (default-to u0 (map-get? user-stakes user))
)

(define-private (update-arbitrator-stats
        (arbitrator principal)
        (resolved bool)
    )
    (let ((current-arbitrator (default-to {
            stake: u0,
            reputation: u0,
            active-disputes: u0,
            total-resolved: u0,
        }
            (map-get? arbitrators arbitrator)
        )))
        (map-set arbitrators arbitrator
            (merge current-arbitrator {
                active-disputes: (- (get active-disputes current-arbitrator) u1),
                total-resolved: (+ (get total-resolved current-arbitrator) u1),
                reputation: (if resolved
                    (+ (get reputation current-arbitrator) u10)
                    (get reputation current-arbitrator)
                ),
            })
        )
    )
)

(define-public (register-arbitrator)
    (let ((current-stake (default-to u0 (map-get? user-stakes tx-sender))))
        (asserts! (>= current-stake ARBITRATOR_STAKE) ERR_INSUFFICIENT_STAKE)
        (asserts! (is-none (map-get? arbitrators tx-sender))
            ERR_ALREADY_ARBITRATOR
        )
        (asserts! (< (var-get total-arbitrators) MAX_ARBITRATORS)
            ERR_NOT_AUTHORIZED
        )
        (map-set arbitrators tx-sender {
            stake: current-stake,
            reputation: u100,
            active-disputes: u0,
            total-resolved: u0,
        })
        (var-set total-arbitrators (+ (var-get total-arbitrators) u1))
        (ok true)
    )
)

(define-public (stake-tokens (amount uint))
    (begin
        (asserts! (> amount u0) ERR_INVALID_AMOUNT)
        (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
        (let ((current-stake (default-to u0 (map-get? user-stakes tx-sender))))
            (map-set user-stakes tx-sender (+ current-stake amount))
            (var-set dao-treasury (+ (var-get dao-treasury) amount))
            (ok amount)
        )
    )
)

(define-public (unstake-tokens (amount uint))
    (let ((current-stake (default-to u0 (map-get? user-stakes tx-sender))))
        (asserts! (>= current-stake amount) ERR_INSUFFICIENT_STAKE)
        (try! (as-contract (stx-transfer? amount tx-sender tx-sender)))
        (map-set user-stakes tx-sender (- current-stake amount))
        (var-set dao-treasury (- (var-get dao-treasury) amount))
        (ok amount)
    )
)

(define-public (create-dispute
        (defendant principal)
        (amount uint)
        (description (string-ascii 500))
    )
    (let (
            (dispute-id (+ (var-get dispute-counter) u1))
            (current-stake (default-to u0 (map-get? user-stakes tx-sender)))
        )
        (asserts! (>= current-stake MIN_STAKE) ERR_INSUFFICIENT_STAKE)
        (asserts! (> amount u0) ERR_INVALID_AMOUNT)
        (asserts! (not (is-eq tx-sender defendant)) ERR_NOT_AUTHORIZED)
        (map-set disputes dispute-id {
            plaintiff: tx-sender,
            defendant: defendant,
            arbitrator: none,
            amount: amount,
            description: description,
            status: "pending",
            created-at: burn-block-height,
            voting-end: (+ burn-block-height VOTING_PERIOD),
            plaintiff-evidence: "",
            defendant-evidence: "",
            resolution: "",
            votes-for-plaintiff: u0,
            votes-for-defendant: u0,
            total-votes: u0,
        })
        (map-set dispute-stakes {
            dispute-id: dispute-id,
            user: tx-sender,
        }
            amount
        )
        (var-set dispute-counter dispute-id)
        (ok dispute-id)
    )
)

(define-public (submit-evidence
        (dispute-id uint)
        (evidence (string-ascii 1000))
    )
    (let ((dispute (try! (get-dispute-or-fail dispute-id))))
        (asserts!
            (or
                (is-eq tx-sender (get plaintiff dispute))
                (is-eq tx-sender (get defendant dispute))
            )
            ERR_NOT_AUTHORIZED
        )
        (asserts! (is-eq (get status dispute) "pending")
            ERR_DISPUTE_ALREADY_RESOLVED
        )
        (if (is-eq tx-sender (get plaintiff dispute))
            (map-set disputes dispute-id
                (merge dispute { plaintiff-evidence: evidence })
            )
            (map-set disputes dispute-id
                (merge dispute { defendant-evidence: evidence })
            )
        )
        (ok true)
    )
)

(define-public (assign-arbitrator (dispute-id uint))
    (let (
            (dispute (try! (get-dispute-or-fail dispute-id)))
            (arbitrator-info (unwrap! (map-get? arbitrators tx-sender) ERR_NOT_ARBITRATOR))
        )
        (asserts! (is-eq (get status dispute) "pending")
            ERR_DISPUTE_ALREADY_RESOLVED
        )
        (asserts! (is-none (get arbitrator dispute)) ERR_DISPUTE_LOCKED)
        (asserts! (< (get active-disputes arbitrator-info) u5) ERR_NOT_AUTHORIZED)
        (map-set disputes dispute-id
            (merge dispute {
                arbitrator: (some tx-sender),
                status: "arbitration",
            })
        )
        (map-set arbitrators tx-sender
            (merge arbitrator-info { active-disputes: (+ (get active-disputes arbitrator-info) u1) })
        )
        (ok true)
    )
)

(define-public (vote-on-dispute
        (dispute-id uint)
        (vote-for-plaintiff bool)
        (stake-amount uint)
    )
    (let (
            (dispute (try! (get-dispute-or-fail dispute-id)))
            (voter-stake (default-to u0 (map-get? user-stakes tx-sender)))
        )
        (asserts! (>= voter-stake stake-amount) ERR_INSUFFICIENT_STAKE)
        (asserts! (> stake-amount u0) ERR_INVALID_AMOUNT)
        (asserts! (is-voting-active dispute) ERR_VOTING_PERIOD_ENDED)
        (asserts! (is-eq (get status dispute) "pending")
            ERR_DISPUTE_ALREADY_RESOLVED
        )
        (asserts!
            (is-none (map-get? votes {
                dispute-id: dispute-id,
                voter: tx-sender,
            }))
            ERR_ALREADY_VOTED
        )
        (asserts! (not (is-eq tx-sender (get plaintiff dispute)))
            ERR_NOT_AUTHORIZED
        )
        (asserts! (not (is-eq tx-sender (get defendant dispute)))
            ERR_NOT_AUTHORIZED
        )
        (map-set votes {
            dispute-id: dispute-id,
            voter: tx-sender,
        } {
            vote: vote-for-plaintiff,
            stake: stake-amount,
        })
        (let ((updated-dispute (if vote-for-plaintiff
                (merge dispute {
                    votes-for-plaintiff: (+ (get votes-for-plaintiff dispute) stake-amount),
                    total-votes: (+ (get total-votes dispute) stake-amount),
                })
                (merge dispute {
                    votes-for-defendant: (+ (get votes-for-defendant dispute) stake-amount),
                    total-votes: (+ (get total-votes dispute) stake-amount),
                })
            )))
            (map-set disputes dispute-id updated-dispute)
            (ok true)
        )
    )
)

(define-public (resolve-dispute-by-voting (dispute-id uint))
    (let ((dispute (try! (get-dispute-or-fail dispute-id))))
        (asserts! (not (is-voting-active dispute)) ERR_VOTING_PERIOD_ACTIVE)
        (asserts! (is-eq (get status dispute) "pending")
            ERR_DISPUTE_ALREADY_RESOLVED
        )
        (asserts! (> (get total-votes dispute) u0) ERR_NOT_AUTHORIZED)
        (let (
                (plaintiff-wins (> (get votes-for-plaintiff dispute)
                    (get votes-for-defendant dispute)
                ))
                (dispute-amount (get amount dispute))
            )
            (if plaintiff-wins
                (begin
                    (try! (as-contract (stx-transfer? dispute-amount tx-sender
                        (get plaintiff dispute)
                    )))
                    (map-set disputes dispute-id
                        (merge dispute {
                            status: "resolved-plaintiff",
                            resolution: "Resolved by community vote in favor of plaintiff",
                        })
                    )
                )
                (begin
                    (try! (as-contract (stx-transfer? dispute-amount tx-sender
                        (get defendant dispute)
                    )))
                    (map-set disputes dispute-id
                        (merge dispute {
                            status: "resolved-defendant",
                            resolution: "Resolved by community vote in favor of defendant",
                        })
                    )
                )
            )
            (ok plaintiff-wins)
        )
    )
)

(define-public (arbitrate-dispute
        (dispute-id uint)
        (resolution (string-ascii 1000))
        (favor-plaintiff bool)
    )
    (let (
            (dispute (try! (get-dispute-or-fail dispute-id)))
            (arbitrator-info (unwrap! (map-get? arbitrators tx-sender) ERR_NOT_ARBITRATOR))
        )
        (asserts! (is-eq (get status dispute) "arbitration") ERR_NOT_AUTHORIZED)
        (asserts! (is-eq (some tx-sender) (get arbitrator dispute))
            ERR_NOT_AUTHORIZED
        )
        (let ((dispute-amount (get amount dispute)))
            (if favor-plaintiff
                (begin
                    (try! (as-contract (stx-transfer? dispute-amount tx-sender
                        (get plaintiff dispute)
                    )))
                    (map-set disputes dispute-id
                        (merge dispute {
                            status: "resolved-plaintiff",
                            resolution: resolution,
                        })
                    )
                )
                (begin
                    (try! (as-contract (stx-transfer? dispute-amount tx-sender
                        (get defendant dispute)
                    )))
                    (map-set disputes dispute-id
                        (merge dispute {
                            status: "resolved-defendant",
                            resolution: resolution,
                        })
                    )
                )
            )
            (update-arbitrator-stats tx-sender true)
            (ok favor-plaintiff)
        )
    )
)

(define-public (escalate-to-arbitration (dispute-id uint))
    (let ((dispute (try! (get-dispute-or-fail dispute-id))))
        (asserts! (not (is-voting-active dispute)) ERR_VOTING_PERIOD_ACTIVE)
        (asserts! (is-eq (get status dispute) "pending")
            ERR_DISPUTE_ALREADY_RESOLVED
        )
        (asserts!
            (or
                (is-eq tx-sender (get plaintiff dispute))
                (is-eq tx-sender (get defendant dispute))
            )
            ERR_NOT_AUTHORIZED
        )
        (map-set disputes dispute-id
            (merge dispute { status: "awaiting-arbitrator" })
        )
        (ok true)
    )
)

(define-public (fund-dispute (dispute-id uint))
    (let (
            (dispute (try! (get-dispute-or-fail dispute-id)))
            (dispute-amount (get amount dispute))
        )
        (asserts! (is-eq tx-sender (get defendant dispute)) ERR_NOT_AUTHORIZED)
        (asserts! (is-eq (get status dispute) "pending")
            ERR_DISPUTE_ALREADY_RESOLVED
        )
        (try! (stx-transfer? dispute-amount tx-sender (as-contract tx-sender)))
        (map-set dispute-stakes {
            dispute-id: dispute-id,
            user: tx-sender,
        }
            dispute-amount
        )
        (ok true)
    )
)

(define-public (withdraw-from-resolved-dispute (dispute-id uint))
    (let (
            (dispute (try! (get-dispute-or-fail dispute-id)))
            (user-stake (default-to u0
                (map-get? dispute-stakes {
                    dispute-id: dispute-id,
                    user: tx-sender,
                })
            ))
        )
        (asserts! (> user-stake u0) ERR_INVALID_AMOUNT)
        (asserts!
            (or
                (is-eq (get status dispute) "resolved-plaintiff")
                (is-eq (get status dispute) "resolved-defendant")
            )
            ERR_DISPUTE_NOT_FOUND
        )
        (let ((is-winner (or
                (and
                    (is-eq (get status dispute) "resolved-plaintiff")
                    (is-eq tx-sender (get plaintiff dispute))
                )
                (and
                    (is-eq (get status dispute) "resolved-defendant")
                    (is-eq tx-sender (get defendant dispute))
                )
            )))
            (if is-winner
                (try! (as-contract (stx-transfer? (* user-stake u2) tx-sender tx-sender)))
                (try! (as-contract (stx-transfer? (/ user-stake u2) tx-sender tx-sender)))
            )
            (map-delete dispute-stakes {
                dispute-id: dispute-id,
                user: tx-sender,
            })
            (ok is-winner)
        )
    )
)

(define-public (claim-voting-rewards (dispute-id uint))
    (let (
            (dispute (try! (get-dispute-or-fail dispute-id)))
            (vote-info (unwrap!
                (map-get? votes {
                    dispute-id: dispute-id,
                    voter: tx-sender,
                })
                ERR_NOT_AUTHORIZED
            ))
        )
        (asserts!
            (or
                (is-eq (get status dispute) "resolved-plaintiff")
                (is-eq (get status dispute) "resolved-defendant")
            )
            ERR_DISPUTE_NOT_FOUND
        )
        (let (
                (voted-correctly (or
                    (and
                        (is-eq (get status dispute) "resolved-plaintiff")
                        (get vote vote-info)
                    )
                    (and
                        (is-eq (get status dispute) "resolved-defendant")
                        (not (get vote vote-info))
                    )
                ))
                (vote-stake (get stake vote-info))
            )
            (if voted-correctly
                (try! (as-contract (stx-transfer? (+ vote-stake (/ vote-stake u10)) tx-sender
                    tx-sender
                )))
                (try! (as-contract (stx-transfer? (/ vote-stake u2) tx-sender tx-sender)))
            )
            (map-delete votes {
                dispute-id: dispute-id,
                voter: tx-sender,
            })
            (ok voted-correctly)
        )
    )
)

(define-public (update-dispute-status
        (dispute-id uint)
        (new-status (string-ascii 30))
    )
    (let ((dispute (try! (get-dispute-or-fail dispute-id))))
        (asserts!
            (or
                (is-eq tx-sender (get plaintiff dispute))
                (is-eq tx-sender (get defendant dispute))
                (is-eq (some tx-sender) (get arbitrator dispute))
            )
            ERR_NOT_AUTHORIZED
        )
        (map-set disputes dispute-id (merge dispute { status: new-status }))
        (ok true)
    )
)

(define-public (challenge-arbitrator-decision (dispute-id uint))
    (let ((dispute (try! (get-dispute-or-fail dispute-id))))
        (asserts!
            (or
                (is-eq tx-sender (get plaintiff dispute))
                (is-eq tx-sender (get defendant dispute))
            )
            ERR_NOT_AUTHORIZED
        )
        (asserts!
            (or
                (is-eq (get status dispute) "resolved-plaintiff")
                (is-eq (get status dispute) "resolved-defendant")
            )
            ERR_NOT_AUTHORIZED
        )
        (map-set disputes dispute-id
            (merge dispute {
                status: "challenged",
                voting-end: (+ burn-block-height VOTING_PERIOD),
            })
        )
        (ok true)
    )
)

(define-public (emergency-pause-dispute (dispute-id uint))
    (let ((dispute (try! (get-dispute-or-fail dispute-id))))
        (asserts! (is-eq (some tx-sender) (get arbitrator dispute))
            ERR_NOT_AUTHORIZED
        )
        (map-set disputes dispute-id (merge dispute { status: "paused" }))
        (ok true)
    )
)

(define-public (resume-dispute (dispute-id uint))
    (let ((dispute (try! (get-dispute-or-fail dispute-id))))
        (asserts! (is-eq (some tx-sender) (get arbitrator dispute))
            ERR_NOT_AUTHORIZED
        )
        (asserts! (is-eq (get status dispute) "paused") ERR_NOT_AUTHORIZED)
        (map-set disputes dispute-id (merge dispute { status: "arbitration" }))
        (ok true)
    )
)

(define-public (quick-settle-dispute
        (dispute-id uint)
        (favor-plaintiff bool)
        (resolution (string-ascii 1000))
    )
    (let (
            (dispute (try! (get-dispute-or-fail dispute-id)))
            (arbitrator-info (unwrap! (map-get? arbitrators tx-sender) ERR_NOT_ARBITRATOR))
            (dispute-amount (get amount dispute))
            (settlement-fee (/ (* dispute-amount QUICK_SETTLEMENT_FEE_PERCENT) u100))
        )
        (asserts! (is-eq (get status dispute) "pending")
            ERR_DISPUTE_ALREADY_RESOLVED
        )
        (asserts! (<= dispute-amount QUICK_SETTLEMENT_THRESHOLD)
            ERR_INVALID_AMOUNT
        )
        (asserts!
            (>= (get reputation arbitrator-info)
                MIN_REPUTATION_FOR_QUICK_SETTLEMENT
            )
            ERR_INSUFFICIENT_STAKE
        )
        (asserts! (< (get active-disputes arbitrator-info) u3) ERR_NOT_AUTHORIZED)
        (if favor-plaintiff
            (begin
                (try! (as-contract (stx-transfer? (- dispute-amount settlement-fee) tx-sender
                    (get plaintiff dispute)
                )))
                (try! (as-contract (stx-transfer? settlement-fee tx-sender tx-sender)))
                (map-set disputes dispute-id
                    (merge dispute {
                        status: "quick-resolved-plaintiff",
                        resolution: resolution,
                        arbitrator: (some tx-sender),
                    })
                )
            )
            (begin
                (try! (as-contract (stx-transfer? (- dispute-amount settlement-fee) tx-sender
                    (get defendant dispute)
                )))
                (try! (as-contract (stx-transfer? settlement-fee tx-sender tx-sender)))
                (map-set disputes dispute-id
                    (merge dispute {
                        status: "quick-resolved-defendant",
                        resolution: resolution,
                        arbitrator: (some tx-sender),
                    })
                )
            )
        )
        (map-set quick-settlements dispute-id {
            arbitrator: tx-sender,
            settled-at: burn-block-height,
            fee-collected: settlement-fee,
        })
        (map-set user-stakes tx-sender
            (+ (default-to u0 (map-get? user-stakes tx-sender)) settlement-fee)
        )
        (var-set quick-settlements-counter
            (+ (var-get quick-settlements-counter) u1)
        )
        (update-arbitrator-stats tx-sender true)
        (ok favor-plaintiff)
    )
)

(define-read-only (get-dispute (dispute-id uint))
    (map-get? disputes dispute-id)
)

(define-read-only (get-user-stake (user principal))
    (default-to u0 (map-get? user-stakes user))
)

(define-read-only (get-arbitrator-info (arbitrator principal))
    (map-get? arbitrators arbitrator)
)

(define-read-only (get-vote-info
        (dispute-id uint)
        (voter principal)
    )
    (map-get? votes {
        dispute-id: dispute-id,
        voter: voter,
    })
)

(define-read-only (get-dispute-stake
        (dispute-id uint)
        (user principal)
    )
    (default-to u0
        (map-get? dispute-stakes {
            dispute-id: dispute-id,
            user: user,
        })
    )
)

(define-read-only (get-dao-stats)
    {
        total-disputes: (var-get dispute-counter),
        total-arbitrators: (var-get total-arbitrators),
        treasury-balance: (var-get dao-treasury),
        current-block: burn-block-height,
    }
)

(define-read-only (is-arbitrator (user principal))
    (is-some (map-get? arbitrators user))
)

(define-read-only (get-voting-power (user principal))
    (calculate-voting-power user)
)

(define-read-only (can-vote-on-dispute
        (dispute-id uint)
        (user principal)
    )
    (match (get-dispute dispute-id)
        dispute (and
            (is-voting-active dispute)
            (is-eq (get status dispute) "pending")
            (> (calculate-voting-power user) u0)
            (not (is-eq user (get plaintiff dispute)))
            (not (is-eq user (get defendant dispute)))
            (is-none (map-get? votes {
                dispute-id: dispute-id,
                voter: user,
            }))
        )
        false
    )
)

(define-read-only (get-dispute-winner (dispute-id uint))
    (match (get-dispute dispute-id)
        dispute (if (> (get votes-for-plaintiff dispute)
                (get votes-for-defendant dispute)
            )
            (some true)
            (if (> (get votes-for-defendant dispute)
                    (get votes-for-plaintiff dispute)
                )
                (some false)
                none
            )
        )
        none
    )
)

(define-read-only (can-quick-settle
        (dispute-id uint)
        (arbitrator principal)
    )
    (match (get-dispute dispute-id)
        dispute (let ((arbitrator-info (map-get? arbitrators arbitrator)))
            (match arbitrator-info
                arb-data (and
                    (is-eq (get status dispute) "pending")
                    (<= (get amount dispute) QUICK_SETTLEMENT_THRESHOLD)
                    (>= (get reputation arb-data)
                        MIN_REPUTATION_FOR_QUICK_SETTLEMENT
                    )
                    (< (get active-disputes arb-data) u3)
                )
                false
            )
        )
        false
    )
)

(define-read-only (get-quick-settlement-info (dispute-id uint))
    (map-get? quick-settlements dispute-id)
)

(define-read-only (get-quick-settlement-stats)
    {
        total-quick-settlements: (var-get quick-settlements-counter),
        quick-settlement-threshold: QUICK_SETTLEMENT_THRESHOLD,
        min-reputation-required: MIN_REPUTATION_FOR_QUICK_SETTLEMENT,
        settlement-fee-percent: QUICK_SETTLEMENT_FEE_PERCENT,
    }
)

(define-public (create-dispute-template
        (name (string-ascii 100))
        (category (string-ascii 50))
        (description (string-ascii 500))
        (min-amount uint)
        (max-amount uint)
        (required-evidence-fields (string-ascii 200))
        (auto-arbitration-eligible bool)
    )
    (let (
            (template-id (+ (var-get template-counter) u1))
            (current-stake (default-to u0 (map-get? user-stakes tx-sender)))
        )
        (asserts! (>= current-stake MIN_STAKE) ERR_INSUFFICIENT_STAKE)
        (asserts! (> (len name) u0) ERR_INVALID_TEMPLATE_DATA)
        (asserts! (> (len category) u0) ERR_INVALID_TEMPLATE_DATA)
        (asserts! (<= min-amount max-amount) ERR_INVALID_TEMPLATE_DATA)
        (map-set dispute-templates template-id {
            name: name,
            category: category,
            description: description,
            min-amount: min-amount,
            max-amount: max-amount,
            required-evidence-fields: required-evidence-fields,
            auto-arbitration-eligible: auto-arbitration-eligible,
            created-by: tx-sender,
            created-at: burn-block-height,
            is-active: true,
            usage-count: u0,
        })
        (let ((category-data (default-to {
                total-templates: u0,
                active-templates: u0,
            }
                (map-get? template-categories category)
            )))
            (map-set template-categories category {
                total-templates: (+ (get total-templates category-data) u1),
                active-templates: (+ (get active-templates category-data) u1),
            })
        )
        (var-set template-counter template-id)
        (ok template-id)
    )
)

(define-public (toggle-template-status (template-id uint))
    (let (
            (template (unwrap! (map-get? dispute-templates template-id)
                ERR_TEMPLATE_NOT_FOUND
            ))
            (current-stake (default-to u0 (map-get? user-stakes tx-sender)))
        )
        (asserts! (>= current-stake MIN_STAKE) ERR_INSUFFICIENT_STAKE)
        (asserts! (is-eq tx-sender (get created-by template)) ERR_NOT_AUTHORIZED)
        (let (
                (new-active-status (not (get is-active template)))
                (category-data (unwrap! (map-get? template-categories (get category template))
                    ERR_TEMPLATE_NOT_FOUND
                ))
            )
            (map-set dispute-templates template-id
                (merge template { is-active: new-active-status })
            )
            (if new-active-status
                (map-set template-categories (get category template)
                    (merge category-data { active-templates: (+ (get active-templates category-data) u1) })
                )
                (map-set template-categories (get category template)
                    (merge category-data { active-templates: (- (get active-templates category-data) u1) })
                )
            )
            (ok new-active-status)
        )
    )
)

(define-public (create-dispute-with-template
        (template-id uint)
        (defendant principal)
        (amount uint)
        (description (string-ascii 500))
        (evidence (string-ascii 1000))
    )
    (let (
            (template (unwrap! (map-get? dispute-templates template-id)
                ERR_TEMPLATE_NOT_FOUND
            ))
            (dispute-id (+ (var-get dispute-counter) u1))
            (current-stake (default-to u0 (map-get? user-stakes tx-sender)))
        )
        (asserts! (get is-active template) ERR_TEMPLATE_INACTIVE)
        (asserts! (>= current-stake MIN_STAKE) ERR_INSUFFICIENT_STAKE)
        (asserts! (> amount u0) ERR_INVALID_AMOUNT)
        (asserts! (not (is-eq tx-sender defendant)) ERR_NOT_AUTHORIZED)
        (asserts! (>= amount (get min-amount template)) ERR_INVALID_AMOUNT)
        (asserts! (<= amount (get max-amount template)) ERR_INVALID_AMOUNT)
        (map-set disputes dispute-id {
            plaintiff: tx-sender,
            defendant: defendant,
            arbitrator: none,
            amount: amount,
            description: description,
            status: (if (get auto-arbitration-eligible template)
                "awaiting-arbitrator"
                "pending"
            ),
            created-at: burn-block-height,
            voting-end: (+ burn-block-height VOTING_PERIOD),
            plaintiff-evidence: evidence,
            defendant-evidence: "",
            resolution: "",
            votes-for-plaintiff: u0,
            votes-for-defendant: u0,
            total-votes: u0,
        })
        (map-set dispute-stakes {
            dispute-id: dispute-id,
            user: tx-sender,
        }
            amount
        )
        (map-set dispute-templates template-id
            (merge template { usage-count: (+ (get usage-count template) u1) })
        )
        (var-set dispute-counter dispute-id)
        (ok dispute-id)
    )
)

(define-read-only (get-dispute-template (template-id uint))
    (map-get? dispute-templates template-id)
)

(define-read-only (get-template-category-stats (category (string-ascii 50)))
    (map-get? template-categories category)
)

(define-read-only (validate-amount-for-template
        (template-id uint)
        (amount uint)
    )
    (match (get-dispute-template template-id)
        template (and
            (get is-active template)
            (>= amount (get min-amount template))
            (<= amount (get max-amount template))
        )
        false
    )
)

(define-read-only (get-template-stats)
    {
        total-templates: (var-get template-counter),
        total-template-usage: (fold +
            (map get-template-usage-count (list u1 u2 u3 u4 u5 u6 u7 u8 u9 u10))
            u0
        ),
    }
)

(define-read-only (get-template-usage-count (template-id uint))
    (match (get-dispute-template template-id)
        template (get usage-count template)
        u0
    )
)

(define-read-only (is-template-auto-arbitration-eligible (template-id uint))
    (match (get-dispute-template template-id)
        template (and
            (get is-active template)
            (get auto-arbitration-eligible template)
        )
        false
    )
)

(define-read-only (get-active-templates-by-category (category (string-ascii 50)))
    (match (get-template-category-stats category)
        category-data (get active-templates category-data)
        u0
    )
)

(define-constant MAX_DISPUTE_BATCH_SIZE u50)

(define-private (is-resolved-status (status (string-ascii 30)))
    (or
        (is-eq status "resolved-plaintiff")
        (is-eq status "resolved-defendant")
        (is-eq status "quick-resolved-plaintiff")
        (is-eq status "quick-resolved-defendant")
    )
)

(define-private (is-quick-status (status (string-ascii 30)))
    (or
        (is-eq status "quick-resolved-plaintiff")
        (is-eq status "quick-resolved-defendant")
    )
)

(define-private (is-challenged-status (status (string-ascii 30)))
    (is-eq status "challenged")
)

(define-private (accumulate-dispute-summary
        (dispute-id uint)
        (acc {
            total: uint,
            open: uint,
            resolved: uint,
            quick-settled: uint,
            challenged: uint,
        })
    )
    (let ((maybe-dispute (map-get? disputes dispute-id)))
        (match maybe-dispute
            dispute (let (
                    (status (get status dispute))
                    (is-resolved (is-resolved-status status))
                    (is-quick (is-quick-status status))
                    (is-challenged (is-challenged-status status))
                )
                {
                    total: (+ (get total acc) u1),
                    open: (+ (get open acc)
                        (if is-resolved
                            u0
                            u1
                        )),
                    resolved: (+ (get resolved acc)
                        (if is-resolved
                            u1
                            u0
                        )),
                    quick-settled: (+ (get quick-settled acc)
                        (if is-quick
                            u1
                            u0
                        )),
                    challenged: (+ (get challenged acc)
                        (if is-challenged
                            u1
                            u0
                        )),
                }
            )
            acc
        )
    )
)

(define-read-only (get-dispute-batch-summary (dispute-ids (list 50 uint)))
    (fold accumulate-dispute-summary dispute-ids {
        total: u0,
        open: u0,
        resolved: u0,
        quick-settled: u0,
        challenged: u0,
    })
)
