# Tier A Anonymous Search Flow

Unsigned users get:

- a server-issued guest cookie
- a secondary fingerprint based on IP, user agent, and accepted language
- server-side quota enforcement via `TIER_A_SEARCH_LIMIT`
- frontend `localStorage` only for UI state, not enforcement

## Sequence Diagram

```mermaid
sequenceDiagram
    participant A as "Alice (unsigned user)"
    participant B as "Browser"
    participant L as "localStorage"
    participant N as "Next API proxy"
    participant K as "Backend"
    participant D as "DB"
    participant M as "Login modal"

    A->>B: Submit query
    B->>N: POST /api/extract-features
    Note over B,N: No guest cookie on first request

    N->>N: Issue guest cookie
    Note over N: hd_tier_a_guest=<uuid>
    N->>K: Forward guest id, IP, user-agent, language

    K->>K: Build actor keys
    Note over K: guest:<cookie-uuid>
    Note over K: guest-fingerprint:<hash(IP|UA|lang)>
    K->>D: Ensure Tier A rows exist
    K->>D: Check quota for both actors
    D-->>K: Both under limit

    K-->>N: 200 + tier headers
    Note over K,N: tier_a, limit=5, remaining=5
    N-->>B: 200 + copied headers + Set-Cookie
    B->>L: Store limit, remaining, loginRequired=false

    B->>N: POST /api/search
    N->>K: Forward same guest id and request signals
    K->>D: Check quota again

    alt Under limit
        K->>K: Run search
        K->>D: Write search under guest actor
        K->>D: Increment guest and fingerprint counts
        K-->>N: 200 + remaining=4
        N-->>B: 200 + copied headers
        B->>L: Update remaining count
        B-->>A: Show results
    else Limit reached
        K-->>N: 403 + login-required=1
        Note over K,N: tier_a, limit=5, remaining=0
        N-->>B: 403 + copied headers
        B->>L: Store loginRequired=true
        B->>B: Throw TierALoginRequiredError
        B->>M: Open login modal
    end
```

## Key Mechanics

- The backend creates two anonymous actors:
  - `guest:<cookie-uuid>`
  - `guest-fingerprint:<hash(IP|UA|lang)>`
- Both actors are checked before expensive work runs.
- A successful `/search` increments both actors.
- Tier A uses `total_search_count`, so it is a fixed anonymous allowance rather than a monthly one.
- `/extract-features` checks allowance but does not currently consume it.

## Response Headers

The backend builds a small allowance contract in
[`services/backend/app/http_server_utils.py`](../services/backend/app/http_server_utils.py):

- `x-homedive-user-tier`
- `x-homedive-search-limit`
- `x-homedive-search-remaining`
- optional `x-homedive-login-required: 1`

Typical responses:

```http
x-homedive-user-tier: tier_a
x-homedive-search-limit: 5
x-homedive-search-remaining: 4
```

```http
x-homedive-user-tier: tier_a
x-homedive-search-limit: 5
x-homedive-search-remaining: 0
x-homedive-login-required: 1
```

The backend uses these headers:

- on successful `/extract-features` to report current allowance
- on successful `/search` to report the updated remaining count
- on `403` when Tier A is exhausted

## Frontend Handling

- The Next API routes forward anonymous request signals upstream and copy Tier A headers back down:
  - [`services/frontend/src/lib/tierAProxy.ts`](../services/frontend/src/lib/tierAProxy.ts)
- The browser stores a small UI state in `localStorage`:
  - `searchLimit`
  - `searchRemaining`
  - `loginRequired`
  - [`services/frontend/src/lib/tierA.ts`](../services/frontend/src/lib/tierA.ts)
- The shared search flow reads those headers after every `/api/extract-features` and `/api/search` call:
  - [`services/frontend/src/lib/searchFlow.ts`](../services/frontend/src/lib/searchFlow.ts)
- If `x-homedive-login-required: 1` is present, the frontend throws `TierALoginRequiredError`.
- The home page and results page catch that error and open the login modal:
  - [`services/frontend/src/app/page.tsx`](../services/frontend/src/app/page.tsx)
  - [`services/frontend/src/app/search/[search_id]/page.tsx`](../services/frontend/src/app/search/[search_id]/page.tsx)

## Important Notes

- `localStorage` is not the source of truth for identity or quota.
- Clearing `localStorage` does not reset the allowance.
- The guest cookie is the primary anchor; the fingerprint is the backstop.
- Anonymous quota actors are stored as deterministic UUIDs in the DB layer because the table expects `user_id` to be a UUID:
  - [`services/backend/app/db_interface.py`](../services/backend/app/db_interface.py)
