defmodule Rune.Prompt.Cache do
  @moduledoc """
  Small file-backed snapshot cache for heavy prompt data.

  The cache is intentionally simple and local:

  - keyed by current working directory
  - stores git/package/runtime metadata
  - allows `prompt render` to stay fast while `prompt refresh` warms data in the background
  """

  @cache_version 1
  @fresh_after_ms 15_000
  @expire_after_ms 1_800_000

  @spec fetch(String.t()) :: {:fresh | :stale, map()} | :miss
  def fetch(cwd) do
    with {:ok, cache} <- read_cache(),
         %{snapshots: snapshots} <- cache,
         snapshot when is_map(snapshot) <- Map.get(snapshots, cwd) do
      freshness(snapshot)
    else
      _ -> :miss
    end
  end

  @spec put(String.t(), map()) :: :ok
  def put(cwd, snapshot) do
    cache =
      case read_cache() do
        {:ok, loaded} -> loaded
        _ -> %{version: @cache_version, snapshots: %{}}
      end

    updated =
      put_in(cache, [:snapshots, cwd], Map.put(snapshot, :collected_at_ms, now_ms()))

    path = cache_path()
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, :erlang.term_to_binary(updated))
    :ok
  end

  @spec cache_path() :: String.t()
  def cache_path do
    base =
      System.get_env("RUNE_CACHE_DIR") ||
        Path.join(System.tmp_dir!(), "rune-#{System.get_env("USER") || "user"}")

    Path.join(base, "rune/prompt_cache.term")
  end

  defp read_cache do
    path = cache_path()

    with true <- File.exists?(path),
         {:ok, binary} <- File.read(path),
         %{version: @cache_version} = cache <- :erlang.binary_to_term(binary) do
      {:ok, cache}
    else
      _ -> {:error, :missing}
    end
  end

  defp freshness(%{collected_at_ms: collected_at_ms} = snapshot) when is_integer(collected_at_ms) do
    age_ms = now_ms() - collected_at_ms

    cond do
      age_ms <= @fresh_after_ms -> {:fresh, snapshot}
      age_ms <= @expire_after_ms -> {:stale, snapshot}
      true -> :miss
    end
  end

  defp freshness(_snapshot), do: :miss

  defp now_ms, do: System.system_time(:millisecond)
end
