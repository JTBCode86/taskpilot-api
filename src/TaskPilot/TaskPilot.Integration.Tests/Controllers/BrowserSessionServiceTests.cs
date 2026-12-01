using System;
using System.Collections.Generic;
using System.IdentityModel.Tokens.Jwt;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Identity;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.FileProviders;
using Microsoft.VisualStudio.TestTools.UnitTesting;
using TaskPilot.API.Auth;
using TaskPilot.API.Controllers;
using TaskPilot.Domain.Entities;
using TaskPilot.Domain.Interfaces;

namespace TaskPilot.Integration.Tests.Controllers
{
    [TestClass]
    public class BrowserSessionServiceTests
    {
        private sealed class Sessions : IBrowserSessionRepository
        {
            public BrowserSession Stored { get; private set; }
            public System.Threading.Tasks.Task AddAsync(BrowserSession session, CancellationToken cancellationToken)
            {
                Stored = session;
                return System.Threading.Tasks.Task.CompletedTask;
            }
            public Task<BrowserSession> FindByHashAsync(string hash, CancellationToken cancellationToken) =>
                System.Threading.Tasks.Task.FromResult(Stored?.TokenHash == hash ? Stored : null);
            public Task<bool> IsActiveAsync(Guid id, int userId, DateTimeOffset now, CancellationToken cancellationToken) =>
                throw new NotSupportedException();
            public System.Threading.Tasks.Task RevokeAsync(Guid id, int userId, DateTimeOffset now, CancellationToken cancellationToken)
            {
                if (Stored.Id == id && Stored.UserId == userId) Stored.RevokedAtUtc = now;
                return System.Threading.Tasks.Task.CompletedTask;
            }
        }

        private sealed class Users : IUserRepository
        {
            public User User { get; set; }
            public Task<User> GetForAuthenticationByIdAsync(int id, CancellationToken cancellationToken = default) =>
                System.Threading.Tasks.Task.FromResult(User?.Id == id ? User : null);
            public Task<bool> ExistsAsync(int id) => throw new NotSupportedException();
            public Task<User> GetByEmailAsync(string email, CancellationToken cancellationToken = default) =>
                System.Threading.Tasks.Task.FromResult(User?.Email == email ? User : null);
            public Task<int> AddForAuthenticationAsync(User user, CancellationToken cancellationToken = default) => throw new NotSupportedException();
            public Task<bool> TryIssueEmailVerificationTokenAsync(int userId, string tokenHash, DateTimeOffset expiresAtUtc, DateTimeOffset sentAtUtc, DateTimeOffset resendAllowedAfterUtc, CancellationToken cancellationToken = default) => throw new NotSupportedException();
            public Task<bool> VerifyEmailTokenAsync(string tokenHash, DateTimeOffset nowUtc, CancellationToken cancellationToken = default) => throw new NotSupportedException();
            public Task<User> GetByIdAsync(int id) => throw new NotSupportedException();
            public Task<IEnumerable<User>> GetAllAsync() => throw new NotSupportedException();
            public Task<int> AddAsync(User entity) => throw new NotSupportedException();
            public System.Threading.Tasks.Task UpdateAsync(User entity) => throw new NotSupportedException();
            public System.Threading.Tasks.Task DeleteAsync(int id) => throw new NotSupportedException();
        }

        private sealed class ProductionEnvironment : IWebHostEnvironment
        {
            public string EnvironmentName { get; set; } = "Production";
            public string ApplicationName { get; set; }
            public string WebRootPath { get; set; }
            public IFileProvider WebRootFileProvider { get; set; }
            public string ContentRootPath { get; set; }
            public IFileProvider ContentRootFileProvider { get; set; }
        }

        [TestMethod]
        public async System.Threading.Tasks.Task BrowserLogin_RequiresSameOriginAndUsesSecureHostCookie()
        {
            const string password = "TestPassword_12345";
            var user = new User { Id = 1, Email = "person@example.test", IsActive = true, EmailVerified = true };
            var hasher = new PasswordHasher<User>();
            user.PasswordHash = hasher.HashPassword(user, password);
            var users = new Users { User = user };
            var tokens = new TokenService(new string('x', 32));
            var controller = new AuthController(
                new AccountService(users, hasher, tokens, null),
                new BrowserSessionService(new Sessions(), users, tokens),
                new ProductionEnvironment());
            var context = new DefaultHttpContext();
            context.Request.Scheme = "https";
            context.Request.Host = new HostString("example.test");
            context.Request.Headers.Origin = "https://example.test";
            context.Request.Headers["X-TaskPilot-Session"] = "1";
            controller.ControllerContext = new ControllerContext { HttpContext = context };
            var request = new LoginRequest { Email = user.Email, Password = password };

            var result = await controller.BrowserLogin(request, CancellationToken.None);
            Assert.IsInstanceOfType(result, typeof(OkObjectResult));
            var cookie = context.Response.Headers.SetCookie.ToString();
            StringAssert.Contains(cookie, "__Host-taskpilot_session=");
            StringAssert.Contains(cookie, "secure");
            StringAssert.Contains(cookie, "httponly");
            StringAssert.Contains(cookie, "samesite=strict");
            StringAssert.Contains(cookie, "path=/");

            context = new DefaultHttpContext();
            context.Request.Scheme = "https";
            context.Request.Host = new HostString("example.test");
            context.Request.Headers.Origin = "https://other.example";
            context.Request.Headers["X-TaskPilot-Session"] = "1";
            controller.ControllerContext = new ControllerContext { HttpContext = context };
            result = await controller.BrowserLogin(request, CancellationToken.None);
            Assert.AreEqual(403, ((ObjectResult)result).StatusCode);
            Assert.IsFalse(context.Response.Headers.ContainsKey("Set-Cookie"));

            context.Request.Scheme = "http";
            context.Request.Headers.Origin = "http://example.test";
            result = await controller.BrowserLogin(request, CancellationToken.None);
            Assert.AreEqual(403, ((ObjectResult)result).StatusCode);
        }

        [TestMethod]
        public async System.Threading.Tasks.Task Session_ExpiresAfterSevenDays_AndRevocationBlocksRefresh()
        {
            var user = new User { Id = 1, IsActive = true, PasswordHash = "original" };
            var sessions = new Sessions();
            var service = new BrowserSessionService(sessions, new Users { User = user }, new TokenService(new string('x', 32)));
            var before = DateTimeOffset.UtcNow;
            var created = await service.CreateAsync(user, CancellationToken.None);
            Assert.IsTrue(created.ExpiresAt >= before.AddDays(7) && created.ExpiresAt <= DateTimeOffset.UtcNow.AddDays(7));
            Assert.AreNotEqual(created.Secret, sessions.Stored.TokenHash);
            Assert.IsNotNull(await service.RefreshAsync(created.Secret, CancellationToken.None));
            sessions.Stored.ExpiresAtUtc = DateTimeOffset.UtcNow.AddSeconds(10);
            var renewed = await service.RefreshAsync(created.Secret, CancellationToken.None);
            var jwt = new JwtSecurityTokenHandler().ReadJwtToken(renewed.AccessToken);
            Assert.IsTrue(jwt.ValidTo <= sessions.Stored.ExpiresAtUtc.UtcDateTime);
            Assert.IsFalse(await service.RevokeCurrentAsync(null, sessions.Stored.Id, user.Id, CancellationToken.None));
            Assert.IsNull(await service.RefreshAsync(created.Secret, CancellationToken.None));
        }

        [TestMethod]
        public async System.Threading.Tasks.Task Session_RejectsExpiredInvalidAndChangedPassword()
        {
            var user = new User { Id = 1, IsActive = true, PasswordHash = "original" };
            var sessions = new Sessions();
            var service = new BrowserSessionService(sessions, new Users { User = user }, new TokenService(new string('x', 32)));
            var created = await service.CreateAsync(user, CancellationToken.None);
            Assert.IsNull(await service.RefreshAsync("invalid", CancellationToken.None));
            user.PasswordHash = "changed";
            Assert.IsNull(await service.RefreshAsync(created.Secret, CancellationToken.None));
            user.PasswordHash = "original";
            sessions.Stored.ExpiresAtUtc = DateTimeOffset.UtcNow;
            Assert.IsNull(await service.RefreshAsync(created.Secret, CancellationToken.None));
        }
    }
}
