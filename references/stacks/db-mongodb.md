# Database: MongoDB

- Collections per aggregate; `ownerId` on every user-owned document with an index; ids are `ObjectId`/UUID.
- IDOR rule: every query includes the owner in the filter (`{ _id, ownerId }`); use typed query builders, never build filters from request bodies. Reject operator injection (`$ne`, `$where`, `$gt` in user input): validate input types strictly and use `mongoSanitize`-style guards.
- Schema validation: JSON Schema validators on collections plus the application's strict input schemas. Migrations: versioned scripts (e.g. `migrate-mongo`).
- Ciphertext fields as `Binary`/string envelopes; blind index as a separate indexed field. Client-side field-level encryption is an alternative only if the user asks.
- No RLS: cross-user tests are mandatory. Multi-document atomicity needs a replica set (transactions); Docker compose must start one (`--replSet`) when transactions are used.
- Docker: `mongo:7` with a named volume, auth enabled (`MONGO_INITDB_ROOT_*` from env), healthcheck with `mongosh --eval "db.adminCommand('ping')"`.
