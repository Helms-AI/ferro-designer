using System;
using System.Collections.Generic;
using System.IO;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace FerroDesigner.WinUI;

public sealed record StorageBackend(string Id, string Name, string ProtocolLabel, bool RequiresNetwork);
public sealed record DeadLetterItem(string OpId, string ProviderId, string Reason, int AttemptCount = 1);

public sealed class StorageAndConnectorsClient
{
    private readonly string? _dlqPath;
    private readonly List<DeadLetterItem> _dlq = new();

    public StorageAndConnectorsClient(string? dlqPath = null)
    {
        _dlqPath = dlqPath;
        if (!string.IsNullOrEmpty(_dlqPath) && File.Exists(_dlqPath))
        {
            try
            {
                var loaded = JsonSerializer.Deserialize<List<DeadLetterItem>>(File.ReadAllText(_dlqPath));
                if (loaded is not null) _dlq.AddRange(loaded);
            }
            catch { /* Ignore corrupt DLQ file */ }
        }
    }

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
        var text = Regex.Replace(input, @"https?://[^/\s:@]+:[^/\s@]+@", "https://[REDACTED]@", RegexOptions.IgnoreCase);
        text = Regex.Replace(text, @"\bBearer\s+[^\s""',;&}\])]+", "Bearer [REDACTED]", RegexOptions.IgnoreCase);
        text = Regex.Replace(text, @"\bBasic\s+[A-Za-z0-9+/=]{6,}", "Basic [REDACTED]", RegexOptions.IgnoreCase);
        text = Regex.Replace(text, @"\b(oauth_token|access_token|refresh_token|api_key|client_secret)=[^\s""',;&}\])]+", "$1=[REDACTED]", RegexOptions.IgnoreCase);
        text = Regex.Replace(text, @"\b(sk-[A-Za-z0-9_\-]+|ghp_[A-Za-z0-9_]+|gho_[A-Za-z0-9_]+|ghu_[A-Za-z0-9_]+|ghs_[A-Za-z0-9_]+|ghr_[A-Za-z0-9_]+|github_pat_[A-Za-z0-9_]+|figd_[A-Za-z0-9_\-]+|AKIA[0-9A-Z]{16})\b", "[REDACTED]");
        return text;
    }

    public void EnqueueDeadLetter(string opId, string providerId, string reason)
    {
        _dlq.Add(new DeadLetterItem(opId, providerId, RedactSecrets(reason), 1));
        SaveDlq();
    }

    public int DeadLetterCount => _dlq.Count;

    public int RetryAllDeadLetters(Func<DeadLetterItem, bool>? handler = null)
    {
        var succeeded = 0;
        var remaining = new List<DeadLetterItem>();
        foreach (var item in _dlq)
        {
            if (handler is not null && handler(item))
            {
                succeeded++;
            }
            else
            {
                remaining.Add(item with { AttemptCount = item.AttemptCount + 1 });
            }
        }
        _dlq.Clear();
        _dlq.AddRange(remaining);
        SaveDlq();
        return succeeded;
    }

    private void SaveDlq()
    {
        if (string.IsNullOrEmpty(_dlqPath)) return;
        var dir = Path.GetDirectoryName(_dlqPath);
        if (!string.IsNullOrEmpty(dir)) Directory.CreateDirectory(dir);
        File.WriteAllText(_dlqPath, JsonSerializer.Serialize(_dlq, new JsonSerializerOptions { WriteIndented = true }));
    }

    private static string Base64Url(byte[] data) =>
        Convert.ToBase64String(data).Replace('+', '-').Replace('/', '_').TrimEnd('=');
}
