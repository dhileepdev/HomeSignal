using Microsoft.Data.Sqlite;

namespace HomeSignal.Windows.Services;

public sealed class MonitorStore
{
    private readonly SqliteConnection _connection;

    public MonitorStore()
    {
        var directory = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "HomeSignal");
        Directory.CreateDirectory(directory);
        _connection = new SqliteConnection(new SqliteConnectionStringBuilder { DataSource = Path.Combine(directory, "network-history.sqlite") }.ToString());
        _connection.Open();
        using var command = _connection.CreateCommand();
        command.CommandText = """
            PRAGMA journal_mode=WAL;
            PRAGMA synchronous=NORMAL;
            CREATE TABLE IF NOT EXISTS targets (
              id TEXT PRIMARY KEY, name TEXT NOT NULL, host TEXT NOT NULL, created_at REAL NOT NULL
            );
            CREATE TABLE IF NOT EXISTS samples (
              id TEXT PRIMARY KEY, device_id TEXT NOT NULL, target_id TEXT NOT NULL,
              observed_at REAL NOT NULL, latency_ms REAL, reachable INTEGER NOT NULL,
              UNIQUE(target_id, observed_at)
            );
            CREATE INDEX IF NOT EXISTS samples_time_idx ON samples(observed_at DESC);
            """;
        command.ExecuteNonQuery();
    }

    public IReadOnlyList<ProbeTarget> GetTargets()
    {
        using var command = _connection.CreateCommand();
        command.CommandText = "SELECT id,name,host,created_at FROM targets ORDER BY created_at,name";
        using var reader = command.ExecuteReader();
        var result = new List<ProbeTarget>();
        while (reader.Read()) result.Add(new(reader.GetString(0), reader.GetString(1), reader.GetString(2), DateTimeOffset.FromUnixTimeMilliseconds((long)(reader.GetDouble(3) * 1000))));
        return result;
    }

    public void AddTarget(ProbeTarget target)
    {
        using var command = _connection.CreateCommand();
        command.CommandText = "INSERT INTO targets(id,name,host,created_at) VALUES($id,$name,$host,$created)";
        command.Parameters.AddWithValue("$id", target.Id);
        command.Parameters.AddWithValue("$name", target.Name);
        command.Parameters.AddWithValue("$host", target.Host);
        command.Parameters.AddWithValue("$created", target.CreatedAt.ToUnixTimeMilliseconds() / 1000d);
        command.ExecuteNonQuery();
    }

    public void RemoveTarget(string id)
    {
        using var transaction = _connection.BeginTransaction();
        using var samples = _connection.CreateCommand();
        samples.Transaction = transaction;
        samples.CommandText = "DELETE FROM samples WHERE target_id=$id";
        samples.Parameters.AddWithValue("$id", id);
        samples.ExecuteNonQuery();
        using var target = _connection.CreateCommand();
        target.Transaction = transaction;
        target.CommandText = "DELETE FROM targets WHERE id=$id";
        target.Parameters.AddWithValue("$id", id);
        target.ExecuteNonQuery();
        transaction.Commit();
    }

    public void Save(ProbeSample sample)
    {
        using var command = _connection.CreateCommand();
        command.CommandText = """
            INSERT OR REPLACE INTO samples(id,device_id,target_id,observed_at,latency_ms,reachable)
            VALUES($id,$device,$target,$time,$latency,$reachable)
            """;
        command.Parameters.AddWithValue("$id", sample.Id);
        command.Parameters.AddWithValue("$device", sample.DeviceId);
        command.Parameters.AddWithValue("$target", sample.TargetId);
        command.Parameters.AddWithValue("$time", sample.ObservedAt.ToUnixTimeMilliseconds() / 1000d);
        command.Parameters.AddWithValue("$latency", (object?)sample.LatencyMs ?? DBNull.Value);
        command.Parameters.AddWithValue("$reachable", sample.Reachable ? 1 : 0);
        command.ExecuteNonQuery();
        using var prune = _connection.CreateCommand();
        prune.CommandText = "DELETE FROM samples WHERE observed_at < $cutoff";
        prune.Parameters.AddWithValue("$cutoff", DateTimeOffset.UtcNow.AddDays(-90).ToUnixTimeMilliseconds() / 1000d);
        prune.ExecuteNonQuery();
    }

    public IReadOnlyList<ProbeSample> GetSamples(string? targetId = null, int limit = 720)
    {
        using var command = _connection.CreateCommand();
        command.CommandText = targetId is null
            ? "SELECT id,device_id,target_id,observed_at,latency_ms,reachable FROM samples ORDER BY observed_at DESC LIMIT $limit"
            : "SELECT id,device_id,target_id,observed_at,latency_ms,reachable FROM samples WHERE target_id=$target ORDER BY observed_at DESC LIMIT $limit";
        if (targetId is not null) command.Parameters.AddWithValue("$target", targetId);
        command.Parameters.AddWithValue("$limit", limit);
        using var reader = command.ExecuteReader();
        var result = new List<ProbeSample>();
        while (reader.Read()) result.Add(new(
            reader.GetString(0), reader.GetString(1), reader.GetString(2),
            DateTimeOffset.FromUnixTimeMilliseconds((long)(reader.GetDouble(3) * 1000)),
            reader.GetInt32(5) == 1,
            reader.IsDBNull(4) ? null : reader.GetDouble(4)));
        result.Reverse();
        return result;
    }
}
