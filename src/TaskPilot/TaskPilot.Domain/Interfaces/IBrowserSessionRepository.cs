using System;
using System.Threading;
using System.Threading.Tasks;
using TaskPilot.Domain.Entities;

namespace TaskPilot.Domain.Interfaces
{
    public interface IBrowserSessionRepository
    {
        System.Threading.Tasks.Task AddAsync(BrowserSession session, CancellationToken cancellationToken);
        Task<BrowserSession> FindByHashAsync(string tokenHash, CancellationToken cancellationToken);
        Task<bool> IsActiveAsync(Guid id, int userId, DateTimeOffset now, CancellationToken cancellationToken);
        System.Threading.Tasks.Task RevokeAsync(Guid id, int userId, DateTimeOffset now, CancellationToken cancellationToken);
    }
}
