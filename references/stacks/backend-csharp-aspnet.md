# Backend: C# (ASP.NET Core 9, minimal APIs or controllers)

No templates: port the design from `templates/server/`.
- Layout: projects `Domain`, `Application`, `Infrastructure`, `Api` (composition root in `Program.cs`); Api references all, Domain references nothing.
- Input: records + FluentValidation or DataAnnotations; reject unknown members with `JsonUnmappedMemberHandling.Disallow`; response DTO records; `ProblemDetails` for errors.
- Actor: `ClaimsPrincipal` from cookie auth; an `ICurrentActor` service exposes it; never read owner or role from the body. Authorization policy `RequireMfa` on every `/api` group.
- Data access: EF Core or Dapper with parameters; owner filter in every owned-data query (global query filter plus explicit `OwnerId ==`); foreign resources → 404. Migrations: EF Core migrations or DbUp (SQL).
- Crypto: `System.Security.Cryptography.AesGcm` (12-byte nonce, AAD); `Konscious.Security.Cryptography` argon2id; `Otp.NET`; `HMACSHA256`.
- Hardening: security headers middleware (`security.md` §4 values) and `UseHsts()` in production, antiforgery / same-origin check, strict CORS, Kestrel limits (`MaxRequestBodySize` 100 KB by default, `RequestHeadersTimeout` 20 s, `MinRequestBodyDataRate`, `MaxRequestHeaderCount`), JSON-only writes (415), request id via `HttpContext.TraceIdentifier`.
- Rate limiting (`security.md` §4.1) with the built-in `Microsoft.AspNetCore.RateLimiting`:
  - `builder.Services.AddRateLimiter(o => { o.RejectionStatusCode = 429; o.OnRejected = ...; o.GlobalLimiter = PartitionedRateLimiter.Create<HttpContext, string>(ctx => RateLimitPartition.GetFixedWindowLimiter(ipKey(ctx), _ => new() { PermitLimit = 300, Window = TimeSpan.FromMinutes(1) })); o.AddPolicy("login-ip", ...); o.AddPolicy("user", ...); })`, `app.UseRateLimiter()`, then `.RequireRateLimiting("login-ip")` on endpoints and groups.
  - `OnRejected` writes `{"error":"rate_limited"}` and sets `Retry-After` from `ctx.Lease.TryGetMetadata(MetadataName.RetryAfter, out var retry)`.
  - Per account (key from the body): a singleton `PartitionedRateLimiter<string>` used in the login handler: `using var lease = await accountLimiter.AcquireAsync("acct:" + hmacEmail); if (!lease.IsAcquired) return 429`.
  - The built-in limiter is per process. Several instances: `RedisRateLimiting.AspNetCore` policies with the same names.
  - Client IP: `UseForwardedHeaders` with `KnownProxies` (or known networks) set to your proxy only; never clear them to trust everyone. Group IPv6 by /56 in `ipKey`.
- Tests: xUnit + `WebApplicationFactory` + Testcontainers; cross-user IDOR tests per endpoint.
- Test command: `dotnet build -warnaserror && dotnet test`.
