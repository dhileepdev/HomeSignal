namespace HomeSignal.Windows.Services;

public sealed record ProbeTarget(string Id, string Name, string Host, DateTimeOffset CreatedAt);
public sealed record ProbeSample(string Id, string DeviceId, string TargetId, DateTimeOffset ObservedAt, bool Reachable, double? LatencyMs);
public sealed record TargetDisplay(string Id, string Name, string Host, string Status, string Latency, string LastSample);
public sealed record SampleDisplay(string Name, string Host, string Status, string Latency, string Time);

public interface IMonitorPage
{
    void Refresh();
}
