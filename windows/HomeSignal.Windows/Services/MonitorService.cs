using System.Net.NetworkInformation;
using HomeSignal.Windows.Services;

namespace HomeSignal.Windows;

public sealed class MonitorService
{
    private readonly MonitorStore _store = new();
    private readonly SemaphoreSlim _roundLock = new(1, 1);
    private readonly string _deviceId;
    private IReadOnlyList<ProbeTarget> _targets;
    private IReadOnlyList<ProbeSample> _samples;

    public event Action? Updated;
    public IReadOnlyList<ProbeTarget> Targets => _targets;
    public IReadOnlyList<ProbeSample> Samples => _samples;
    public DateTimeOffset? LastProbe { get; private set; }
    public string Message { get; private set; } = "Starting local monitor";

    public MonitorService()
    {
        var directory = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "HomeSignal");
        var deviceIdPath = Path.Combine(directory, "device-id.txt");
        _deviceId = File.Exists(deviceIdPath) ? File.ReadAllText(deviceIdPath).Trim() : Guid.NewGuid().ToString();
        if (!File.Exists(deviceIdPath)) File.WriteAllText(deviceIdPath, _deviceId);
        _targets = _store.GetTargets();
        if (_targets.Count == 0)
        {
            foreach (var target in DefaultTargets()) _store.AddTarget(target);
            _targets = _store.GetTargets();
        }
        _samples = LoadRecentSamples();
        Message = "Monitoring from this PC";
    }

    public string Health
    {
        get
        {
            var latest = Targets.Where(t => t.Id.StartsWith("wan-", StringComparison.Ordinal))
                .Select(t => Samples.LastOrDefault(s => s.TargetId == t.Id))
                .Where(s => s is not null && DateTimeOffset.UtcNow - s.ObservedAt < TimeSpan.FromSeconds(30))
                .Cast<ProbeSample>().ToArray();
            if (latest.Length == 0) return "Collecting";
            var reachable = latest.Count(s => s.Reachable);
            return reachable == latest.Length ? "Healthy" : reachable == 0 ? "Down" : "Degraded";
        }
    }

    public string MainLatency
    {
        get
        {
            var sample = Samples.LastOrDefault(s => s.TargetId == "wan-cloudflare");
            return sample is not null && sample.Reachable && sample.LatencyMs is double ms && DateTimeOffset.UtcNow - sample.ObservedAt < TimeSpan.FromSeconds(30)
                ? $"{ms:0.0} ms" : "—";
        }
    }

    public void AddTarget(string name, string host)
    {
        name = name.Trim(); host = host.Trim();
        if (name.Length == 0 || host.Length == 0 || host.Any(char.IsWhiteSpace) || host.Length > 253)
            throw new ArgumentException("Enter a name and a valid host or IP address.");
        if (Targets.Any(t => string.Equals(t.Host, host, StringComparison.OrdinalIgnoreCase)))
            throw new ArgumentException("That host is already monitored.");
        _store.AddTarget(new(Guid.NewGuid().ToString(), name, host, DateTimeOffset.UtcNow));
        _targets = _store.GetTargets();
        _samples = LoadRecentSamples();
        Updated?.Invoke();
    }

    public void RemoveTarget(string id)
    {
        _store.RemoveTarget(id);
        _targets = _store.GetTargets();
        _samples = LoadRecentSamples();
        Updated?.Invoke();
    }

    public async Task ProbeNowAsync()
    {
        if (!await _roundLock.WaitAsync(0)) return;
        try
        {
            var configured = Targets.ToArray();
            var results = await Task.WhenAll(configured.Select(PingAsync));
            foreach (var sample in results) _store.Save(sample);
            _samples = LoadRecentSamples();
            LastProbe = DateTimeOffset.UtcNow;
            Message = "Probing this network every 10 seconds";
            Updated?.Invoke();
        }
        finally { _roundLock.Release(); }
    }

    private async Task<ProbeSample> PingAsync(ProbeTarget target)
    {
        var started = DateTimeOffset.UtcNow;
        try
        {
            using var ping = new Ping();
            var reply = await ping.SendPingAsync(target.Host, 1500);
            var reachable = reply.Status == IPStatus.Success;
            return new(Guid.NewGuid().ToString(), _deviceId, target.Id, started, reachable, reachable ? reply.RoundtripTime : null);
        }
        catch
        {
            return new(Guid.NewGuid().ToString(), _deviceId, target.Id, started, false, null);
        }
    }

    private IReadOnlyList<ProbeSample> LoadRecentSamples() => Targets
        .SelectMany(target => _store.GetSamples(target.Id, 720))
        .OrderBy(sample => sample.ObservedAt).ToArray();

    private static IReadOnlyList<ProbeTarget> DefaultTargets()
    {
        var result = new List<ProbeTarget>();
        var gateway = NetworkInterface.GetAllNetworkInterfaces()
            .Where(adapter => adapter.OperationalStatus == OperationalStatus.Up)
            .SelectMany(adapter => adapter.GetIPProperties().GatewayAddresses)
            .Select(gatewayAddress => gatewayAddress.Address)
            .FirstOrDefault(address => address.AddressFamily == System.Net.Sockets.AddressFamily.InterNetwork);
        if (gateway is not null) result.Add(new($"gateway-{gateway}", "Local gateway", gateway.ToString(), DateTimeOffset.UtcNow));
        result.Add(new("wan-cloudflare", "Cloudflare DNS", "1.1.1.1", DateTimeOffset.UtcNow));
        result.Add(new("wan-google", "Google DNS", "8.8.8.8", DateTimeOffset.UtcNow));
        result.Add(new("wan-quad9", "Quad9 DNS", "9.9.9.9", DateTimeOffset.UtcNow));
        return result;
    }
}
