using System;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.EntityFrameworkCore;
using TaskPilot.Domain.Entities;
using TaskPilot.Domain.Interfaces;

namespace TaskPilot.Infrastructure.Data.Repositories
{
    public sealed class BrowserSessionRepository : IBrowserSessionRepository
    {
        private readonly ApplicationDbContext _context;

        public BrowserSessionRepository(ApplicationDbContext context) => _context = context;

        public async System.Threading.Tasks.Task AddAsync(BrowserSession session, CancellationToken cancellationToken)
        {
            _context.BrowserSessions.Add(session);
            await _context.SaveChangesAsync(cancellationToken);
        }

        public Task<BrowserSession> FindByHashAsync(string tokenHash, CancellationToken cancellationToken) =>
            _context.BrowserSessions.AsNoTracking().FirstOrDefaultAsync(session => session.TokenHash == tokenHash, cancellationToken);

        public Task<bool> IsActiveAsync(Guid id, int userId, DateTimeOffset now, CancellationToken cancellationToken) =>
            _context.BrowserSessions.AnyAsync(session =>
                session.Id == id && session.UserId == userId &&
                session.RevokedAtUtc == null && session.ExpiresAtUtc > now, cancellationToken);

        public async System.Threading.Tasks.Task RevokeAsync(Guid id, int userId, DateTimeOffset now, CancellationToken cancellationToken)
        {
            await _context.BrowserSessions.Where(session =>
                session.Id == id && session.UserId == userId && session.RevokedAtUtc == null)
                .ExecuteUpdateAsync(setters => setters.SetProperty(session => session.RevokedAtUtc, now), cancellationToken);
        }
    }
}
