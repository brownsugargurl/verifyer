;; InvariantGuard - Invariant Checking System

(define-constant err-not-found (err u801))
(define-constant err-unauthorized (err u802))

(define-constant severity-critical u4)
(define-constant severity-high u3)
(define-constant severity-medium u2)

(define-map invariant-checks
    { target-contract: principal, check-id: uint }
    {
        evaluated-at: uint,
        total-invariants: uint,
        violated: uint,
        all-passed: bool
    }
)

(define-map violation-findings
    { target-contract: principal, check-id: uint, finding-id: uint }
    {
        invariant-name: (string-ascii 64),
        severity: uint,
        description: (string-ascii 128),
        remediation: (string-ascii 128)
    }
)

(define-map contract-profiles
    { target-contract: principal }
    {
        total-checks: uint,
        last-check-id: uint,
        first-check-block: uint,
        cumulative-violations: uint
    }
)

(define-data-var check-counter uint u0)

(define-private (save-violation
    (target-contract principal)
    (check-id uint)
    (finding-id uint)
    (name (string-ascii 64))
    (sev uint)
    (desc (string-ascii 128))
    (fix (string-ascii 128)))

    (map-set violation-findings
        { target-contract: target-contract, check-id: check-id, finding-id: finding-id }
        {
            invariant-name: name,
            severity: sev,
            description: desc,
            remediation: fix
        }
    )
)

(define-public (evaluate-invariants
    (target-contract principal)
    (total-supply uint)
    (sum-of-balances uint)
    (owner (optional principal))
    (previous-counter uint)
    (current-counter uint)
    (approved-amount uint)
    (owner-balance uint)
    (deadline uint))

    (let (
        (check-id (var-get check-counter))
        (now stacks-block-height)
        (f1 (not (is-eq total-supply sum-of-balances)))
        (f2 (is-none owner))
        (f3 (< current-counter previous-counter))
        (f4 (> approved-amount owner-balance))
        (f5 (<= deadline now))
        (total-violated (+
            (if f1 u1 u0)
            (+ (if f2 u1 u0)
            (+ (if f3 u1 u0)
            (+ (if f4 u1 u0)
               (if f5 u1 u0))))))
    )
        (map-set invariant-checks
            { target-contract: target-contract, check-id: check-id }
            {
                evaluated-at: now,
                total-invariants: u5,
                violated: total-violated,
                all-passed: (is-eq total-violated u0)
            }
        )

        (and f1 (save-violation target-contract check-id u1
            "balance-conservation" severity-critical
            "Total supply does not match sum of balances"
            "Update total-supply atomically with every mint and burn"))
        (and f2 (save-violation target-contract check-id u2
            "owner-non-null" severity-critical
            "Contract owner is null"
            "Always transfer ownership to a valid principal"))
        (and f3 (save-violation target-contract check-id u3
            "monotonic-counter" severity-high
            "Counter decreased from its previous value"
            "Assert current >= previous before every counter update"))
        (and f4 (save-violation target-contract check-id u4
            "approval-within-balance" severity-high
            "Approved amount exceeds owner balance"
            "Cap approvals at the owner current balance"))
        (and f5 (save-violation target-contract check-id u5
            "deadline-not-expired" severity-medium
            "Operation deadline has passed"
            "Assert deadline > stacks-block-height before processing"))

        (map-set contract-profiles
            { target-contract: target-contract }
            (match (map-get? contract-profiles { target-contract: target-contract })
                existing {
                    total-checks: (+ (get total-checks existing) u1),
                    last-check-id: check-id,
                    first-check-block: (get first-check-block existing),
                    cumulative-violations: (+ (get cumulative-violations existing) total-violated)
                }
                {
                    total-checks: u1,
                    last-check-id: check-id,
                    first-check-block: now,
                    cumulative-violations: total-violated
                }
            )
        )

        (var-set check-counter (+ check-id u1))
        (ok {
            check-id: check-id,
            violated: total-violated,
            all-passed: (is-eq total-violated u0)
        })
    )
)

(define-read-only (get-check-results (target-contract principal) (check-id uint))
    (map-get? invariant-checks { target-contract: target-contract, check-id: check-id })
)

(define-read-only (get-violation-details (target-contract principal) (check-id uint) (finding-id uint))
    (map-get? violation-findings
        { target-contract: target-contract, check-id: check-id, finding-id: finding-id })
)

(define-read-only (get-contract-profile (target-contract principal))
    (map-get? contract-profiles { target-contract: target-contract })
)

(define-read-only (all-invariants-passed (target-contract principal) (check-id uint))
    (match (map-get? invariant-checks { target-contract: target-contract, check-id: check-id })
        result (ok (get all-passed result))
        err-not-found
    )
)

(define-read-only (get-total-checks)
    (ok (var-get check-counter))
)