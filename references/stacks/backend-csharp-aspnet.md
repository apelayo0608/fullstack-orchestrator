# Backend: C# (ASP.NET Core 9, minimal APIs or controllers)

No templates: port the design from `templates/server/`.
- Layout: projects `Domain`, `Application`, `Infrastructure`, `Api` (composition root in `Program.cs`); Api references all, Domain references nothing.
- Input: records + FluentValidation or DataAnnotations; reject unknown members with `JsonUnmappedMemberHandling.Disallow`; response DTO records; `ProblemDetails` for errors.
- Actor: `ClaimsPrincipal` from cookie auth; an `ICurrentActor` service exposes it; never read owner or role from the body. Authorization policy `RequireMfa` on every `/api` group.
- Data access: EF Core or Dapper with parameters; owner filter in every owned-data query (global query filter plus explicit `OwnerId ==`); foreign resources → 404. Migrations: EF Core migrations or DbUp (SQL).
- Crypto: `System.Security.Cryptography.AesGcm` (12-byte nonce, AAD); `Konscious.Security.Cryptography` argon2id; `Otp.NET`; `HMACSHA256`.
- Hardening: security headers, antiforgery / same-origin check, `AddRateLimiter`, strict CORS.
- Tests: xUnit + `WebApplicationFactory` + Testcontainers; cross-user IDOR tests per endpoint.
- Test command: `dotnet build -warnaserror && dotnet test`.
