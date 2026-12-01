using System;

namespace TaskPilot.Domain.Entities
{
    public sealed class BrowserSession
    {
        public Guid Id { get; set; }
        public int UserId { get; set; }
        public string TokenHash { get; set; }
        public string PasswordStamp { get; set; }
        public DateTimeOffset ExpiresAtUtc { get; set; }
        public DateTimeOffset? RevokedAtUtc { get; set; }
    }
}
