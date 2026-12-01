using System;
using System.Linq;
using System.Security.Cryptography;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using TaskPilot.Domain.Entities;
using TaskPilot.Domain.Interfaces;

namespace TaskPilot.API.Auth
{
    public interface IBrowserSessionService
    {
        Task<(string Secret, DateTimeOffset ExpiresAt, TokenResponse Token)> CreateAsync(User user, CancellationToken cancellationToken);
        Task<TokenResponse> RefreshAsync(string secret, CancellationToken cancellationToken);
        System.Threading.Tasks.Task RevokeAsync(string secret, CancellationToken cancellationToken);
        Task<bool> RevokeCurrentAsync(string secret, Guid sessionId, int userId, CancellationToken cancellationToken);
    }

    public sealed class BrowserSessionService : IBrowserSessionService
    {
        private readonly IBrowserSessionRepository _sessions;
        private readonly IUserRepository _users;
        private readonly TokenService _tokens;

        public BrowserSessionService(IBrowserSessionRepository sessions, IUserRepository users, TokenService tokens)
        {
            _sessions = sessions;
            _users = users;
            _tokens = tokens;
        }

        public async Task<(string Secret, DateTimeOffset ExpiresAt, TokenResponse Token)> CreateAsync(User user, CancellationToken cancellationToken)
        {
            var secret = Convert.ToHexString(RandomNumberGenerator.GetBytes(32));
            var session = new BrowserSession
            {
                Id = Guid.NewGuid(),
                UserId = user.Id,
                TokenHash = Hash(secret),
                PasswordStamp = _tokens.PasswordStamp(user.PasswordHash),
                ExpiresAtUtc = DateTimeOffset.UtcNow.AddDays(7)
            };
            await _sessions.AddAsync(session, cancellationToken);
            return (secret, session.ExpiresAtUtc, _tokens.Create(user, session.Id, session.ExpiresAtUtc));
        }

        public async Task<TokenResponse> RefreshAsync(string secret, CancellationToken cancellationToken)
        {
            if (!IsValidSecret(secret))
                return null;
            var session = await _sessions.FindByHashAsync(Hash(secret), cancellationToken);
            if (session == null || session.RevokedAtUtc != null || session.ExpiresAtUtc <= DateTimeOffset.UtcNow)
                return null;
            var user = await _users.GetForAuthenticationByIdAsync(session.UserId, cancellationToken);
            if (!_tokens.IsCurrent(user, session.PasswordStamp))
                return null;
            return _tokens.Create(user, session.Id, session.ExpiresAtUtc);
        }

        public async System.Threading.Tasks.Task RevokeAsync(string secret, CancellationToken cancellationToken)
        {
            if (!IsValidSecret(secret))
                return;
            var session = await _sessions.FindByHashAsync(Hash(secret), cancellationToken);
            if (session != null)
                await _sessions.RevokeAsync(session.Id, session.UserId, DateTimeOffset.UtcNow, cancellationToken);
        }

        public async Task<bool> RevokeCurrentAsync(string secret, Guid sessionId, int userId, CancellationToken cancellationToken)
        {
            var cookieSession = IsValidSecret(secret)
                ? await _sessions.FindByHashAsync(Hash(secret), cancellationToken)
                : null;
            await _sessions.RevokeAsync(sessionId, userId, DateTimeOffset.UtcNow, cancellationToken);
            return cookieSession?.Id == sessionId && cookieSession.UserId == userId;
        }

        private static bool IsValidSecret(string secret) =>
            secret != null && secret.Length == 64 && secret.All(Uri.IsHexDigit);

        private static string Hash(string secret) =>
            Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(secret)));
    }
}
