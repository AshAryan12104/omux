# Omnix-managed cloud workspaces

An Omnix user creates a Linux workspace from Omux, opens it on their Mac, and continues the same terminal session from an Android or iPhone signed in to their Omnix account. The workspace keeps running when either app disconnects. The service assigns and discovers the connection automatically.

## System design

~~~mermaid
flowchart LR
    Desktop[Omux for Mac] --> API[Omnix cloud API]
    Mobile[Omux for mobile] --> API
    API --> Data[(Supabase machine and job records)]
    Worker[Provisioning worker] --> Data
    Worker --> Provider[VM provider]
    Provider --> VM[Workspace VM with persistent volume]
    Desktop --> Relay[Session relay]
    Mobile --> Relay
    VM --> Relay
~~~

The existing Omnix FastAPI backend is the control plane. It verifies the same Supabase user identity already used for Omux account discovery. New cloud routes should use the authentication and access patterns in `backend/app/core/security.py` and `backend/app/routers/cli_devices.py`. The existing device directory continues serving desktop-to-phone sessions. Cloud machine records contain machine metadata and access references.

A worker claims durable provisioning jobs and calls a provider adapter. The adapter handles VM and volume creation, startup, shutdown, and deletion. Its provider identifiers and credentials stay server-side. The first release supports one approved Linux image, a region that the operator configures, and one persistent volume per machine.

Each VM runs a terminal supervisor and maintains an outbound authenticated connection to the relay. The relay joins the desktop or phone to a selected machine and terminal. It transports terminal bytes and resize requests and enforces attachment permissions. The VM owns shell lifetime and bounded scrollback so reconnects return to the same shell. A stopped VM retains its volume and starts fresh processes when booted again.

## Lifecycle and API

| Request | Result |
| --- | --- |
| `GET /v1/cloud/machines` | List the signed-in user's visible machines, readiness, region, and last activity. |
| `POST /v1/cloud/machines` | Validate the image, region, and quota. Create a durable provisioning job and return the machine and job IDs. |
| `GET /v1/cloud/machines/{id}` | Return status and the last failure that the owner can act on. |
| `POST /v1/cloud/machines/{id}/start` | Start a stopped machine. Return the existing job if a start is already queued. |
| `POST /v1/cloud/machines/{id}/stop` | Stop compute while retaining the volume. |
| `GET /v1/cloud/machines/{id}/terminals` | List live terminal IDs, titles, and pane metadata. |
| `POST /v1/cloud/machines/{id}/attachments` | Return an expiring, scoped relay ticket for a viewer or controller. |
| `DELETE /v1/cloud/machines/{id}` | Queue deletion of the machine and volume after the owner confirms the action. |

Provisioning begins in `creating` and reaches `ready` after the VM authenticates to the relay. The other states are `stopping`, `stopped`, `starting`, `deleting`, and `failed`. The app shows pending states and offers retry after a recoverable failure.

The create, start, and stop calls accept an idempotency key. The server stores it with the owner and action. The worker updates the record and job together, records provider resource IDs as soon as allocation succeeds, and uses those IDs to reconcile retries and clean up incomplete allocations. A machine remains visible as deleting until the worker verifies deletion.

## Access and retention

- The API checks machine ownership or an explicit share grant on every operation. A guessed machine or terminal ID has no authority.
- The VM redeems a single-use bootstrap credential for its relay identity. Desktop and phone tickets are scoped to a user, device, machine, terminal, and operation. A controller can send input and resize. A viewer can read output. A ticket has a short expiration and can be revoked.
- A VM receives only its own volume and credentials. Provisioning credentials belong to the worker. The relay and API receive scoped credentials for their own operations.
- The worker enforces per-account machine limits and an operator-defined spending limit before provisioning. An idle policy can stop compute while preserving the disk. Machine and storage charges appear separately.
- Audit entries record which account created, attached to, stopped, or deleted a machine. Terminal output and input stay out of control-plane audit logs. Scrollback lives with the terminal supervisor and has a size limit.

## Delivery and validation

1. Implement the cloud router, machine and operation records, owner checks, worker leases, and a fake provider for lifecycle tests in Omnix.
2. Connect an approved provider to a staging worker and test repeated requests, interrupted provisioning, failed boot, and volume deletion.
3. Build the relay and runner attachment. Verify that a controller can answer a live prompt from a phone on cellular data, a viewer cannot send input, and revoked devices lose access.
4. Add **Cloud Workspaces** to Omux desktop and mobile. Use the existing Omnix sign-in, then show the same machine and terminal IDs on both devices.
5. Run an end-to-end interruption test. Create a machine, start a shell, disconnect the Mac, answer a prompt from mobile, reconnect, stop and restart compute, and verify the persistent volume.

This is the service design. Provisioning and the relay require a deployed worker, a configured VM provider, and a staging Omnix environment.
