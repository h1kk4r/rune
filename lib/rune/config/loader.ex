defmodule Rune.Config.Loader do
  @moduledoc """
  Loads a user prompt config module from disk.

  Rune looks for a config in this order:

  - `RUNE_CONFIG`
  - `~/.config/rune/config.exs`

  The file should define a module that uses `Rune.Config`. The last such module
  found in the evaluated file becomes the active prompt config.
  """

  @default_relative_path ".config/rune/config.exs"

  @type result :: {:ok, module()} | {:error, term()}

  @spec load() :: result()
  def load do
    with {:ok, path} <- config_path(),
         true <- File.exists?(path) || {:error, :missing},
         before_modules <- MapSet.new(loaded_modules()),
         {:ok, _result} <- eval_file(path),
         after_modules <- loaded_modules(),
         {:ok, module} <- config_module(before_modules, after_modules) do
      {:ok, module}
    end
  end

  @spec config_path() :: {:ok, String.t()} | {:error, :missing_home}
  def config_path do
    case System.get_env("RUNE_CONFIG") do
      path when is_binary(path) and path != "" ->
        {:ok, Path.expand(path)}

      _ ->
        case System.user_home() do
          nil -> {:error, :missing_home}
          home -> {:ok, Path.join(home, @default_relative_path)}
        end
    end
  end

  defp eval_file(path) do
    Code.eval_file(path)
    {:ok, path}
  rescue
    error -> {:error, error}
  end

  defp loaded_modules do
    :code.all_loaded()
    |> Enum.map(fn {module, _file} -> module end)
  end

  defp config_module(before_modules, after_modules) do
    new_modules =
      after_modules
      |> Enum.reject(&MapSet.member?(before_modules, &1))
      |> Enum.filter(&function_exported?(&1, :__rune_config__, 0))

    case List.last(new_modules) do
      nil -> {:error, :no_rune_config_module}
      module -> {:ok, module}
    end
  end
end
