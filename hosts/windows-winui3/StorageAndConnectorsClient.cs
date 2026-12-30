using System;
using System.Collections.Generic;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;

namespace FerroDesigner.WinUI;

public sealed record StorageBackend(string Id, string Name, string ProtocolLabel, bool RequiresNetwork);
public sealed record DeadLetterItem(string OpId, string ProviderId, string Reason);

public sealed class StorageAndConnectorsClient
{
    private readonly List<DeadLetterItem> _dlq = new();

    // Windows exposes 8 storage backends (Apple iCloud Drive container is macOS-only and omitted).
    public IReadOnlyList<StorageBackend> AvailableProviders() => new[]
    {
        new StorageBackend("local-vault", "Local Vault", "Filesystem", false),
        new StorageBackend("git", "Git / GitHub", "Git HTTPS", true),
        new StorageBackend("google-drive", "Google Drive", "OAuth PKCE", true),
        new StorageBackend("onedrive", "OneDrive", "OAuth PKCE", true),
        new StorageBackend("dropbox", "Dropbox", "OAuth PKCE", true),
        new StorageBackend("box", "Box", "OAuth PKCE", true),
        new StorageBackend("nextcloud-webdav", "Nextcloud / WebDAV", "HTTPS", true),
        new StorageBackend("s3-compatible", "S3-Compatible", "S3 API", true),
    };

    public (string Verifier, string Challenge) CreatePkcePair()
    {
        var bytes = RandomNumberGenerator.GetBytes(32);
        var verifier = Base64Url(bytes);
        var digest = SHA256.HashData(Encoding.UTF8.GetBytes(verifier));
        return (verifier, Base64Url(digest));
    }

    public static string RedactSecrets(string input)
    {
        var text = Regex.Replace(input, @"Bearer\s+[^\s""',;&}\])]+", "Bearer [REDACTED]");
        text = Regex.Replace(text, @"oauth_token=[^\s""',;&}\])]+", "oauth_token=[REDACTED]");
        text = Regex.Replace(text, @"(sk-|ghp_|gho_)[A-Za-z0-9_\-]+", "[REDACTED]");
        return text;
    }

    public void EnqueueDeadLetter(string opId, string providerId, string reason) =>
        _dlq.Add(new DeadLetterItem(opId, providerId, RedactSecrets(reason)));

    public int DeadLetterCount => _dlq.Count;

    public int RetryAllDeadLetters()
    {
        var count = _dlq.Count;
        _dlq.Clear();
        return count;
    }

    private static string Base64Url(byte[] data) =>
        Convert.ToBase64String(data).Replace('+', '-').Replace('/', '_').TrimEnd('=');
}
