defmodule RuneTest do
  use ExUnit.Case
  doctest Rune
  import ExUnit.CaptureIO

  defmodule ExamplePrompt do
    use Rune.Config

    palette do
      color(:ok, "#7ee787")
      color(:warn, "#f2cc60")
      color(:git_branch, "#ff7b72")
    end

    layout("""
    top:
      "│ " | cwd | " on "?git | git.branch | git.dirty
      | " is "?package | package | " via "?runtime | runtime

    bottom:
      "│ "
    """)

    element :git do
      style(:clean, fg: :git_branch)
      style(:dirty, fg: :warn)
    end
  end

  test "renders the reference prompt shape from context" do
    context = %{
      cwd: "~/project/git_repo",
      git: %{branch: "main", dirty?: true, ahead: 0, behind: 0},
      package: %{icon: "📦", version: "1.0.0"},
      runtime: %{icon: "🦀", version: "1.58.1"},
      status_code: 0,
      duration_ms: 0,
      prompt_char: "❯"
    }

    assert Rune.Prompt.Default.render(context, target: :plain, width: 120) ==
             "│ ~/project/git_repo on main* is 📦 1.0.0 via 🦀 1.58.1\n│ "
  end

  test "user config renderer uses styled layout semantics" do
    context = %{
      cwd: "~/project/git_repo",
      git: %{branch: "main", dirty: "*"},
      package: %{icon: "📦", version: "1.0.0"},
      runtime: %{icon: "🦀", version: "1.58.1"},
      status_code: 1
    }

    assert ExamplePrompt.render_prompt(context, target: :plain, width: 120) ==
             "│ ~/project/git_repo on main* is 📦 1.0.0 via 🦀 1.58.1\n│ "
  end

  test "skips conditional literals when referenced data is missing" do
    layout = """
    top:
      cwd | " via "?runtime | runtime
    """

    assert Rune.render(layout, %{cwd: "~/project"}) == "~/project"
  end

  test "fills the rest of the line width" do
    layout = """
    top:
      status | fill | prompt_char
    """

    assert Rune.render(layout, %{status: "ok", prompt_char: "❯"}, width: 10) == "ok       ❯"
  end

  test "compiles config metadata for palette and element styles" do
    config = ExamplePrompt.__rune_config__()

    assert config.palette == %{ok: "#7ee787", warn: "#f2cc60", git_branch: "#ff7b72"}
    assert config.elements.git.styles.clean == %{fg: :git_branch}
    assert config.elements.git.styles.dirty == %{fg: :warn}
  end

  test "default prompt renders status and duration badges" do
    context = %{
      cwd: "~/project/git_repo",
      git: %{branch: "main", dirty?: true, ahead: 1, behind: 2},
      status_code: 1,
      duration_ms: 7_712,
      prompt_char: "❯"
    }

    assert Rune.Prompt.Default.render(context, width: 120, target: :plain) ==
             "│ ~/project/git_repo on main* +1 -2 · 7s 712ms\n│ "
  end

  test "collector detects versions from fixture files" do
    base = System.tmp_dir!()
    dir = Path.join(base, "rune-fixture-#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    File.write!(Path.join(dir, "package.json"), ~s({"name":"demo","version":"1.2.3"}))

    assert Rune.Prompt.Collector.package_context(dir) == %{ecosystem: :node, icon: "📦", version: "1.2.3"}
  end

  test "collector exposes richer git state markers" do
    base = System.tmp_dir!()
    dir = Path.join(base, "rune-git-fixture-#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    System.cmd("git", ["init"], cd: dir)
    System.cmd("git", ["config", "user.email", "rune@example.com"], cd: dir)
    System.cmd("git", ["config", "user.name", "Rune Test"], cd: dir)
    File.write!(Path.join(dir, "README.md"), "demo")
    System.cmd("git", ["add", "README.md"], cd: dir)
    System.cmd("git", ["commit", "-m", "init"], cd: dir)
    File.mkdir_p!(Path.join(dir, ".git/rebase-merge"))

    git = Rune.Prompt.Collector.git_context(dir)
    assert git.state == :rebase
    assert Map.has_key?(git, :stash_count)
  end

  test "context capture hydrates shared data on cache miss" do
    cwd = File.cwd!()
    cache_path = Rune.Prompt.Cache.cache_path()
    if File.exists?(cache_path), do: File.rm(cache_path)

    context = Rune.Prompt.Context.capture(status: 7, duration_ms: 1234)

    assert context.cwd == cwd |> String.replace_prefix(System.user_home() || "", "~")
    assert context.status_code == 7
    assert context.duration_ms == 1234
    assert context.package == "📦 0.1.0"
    assert context.runtime == "💧 1.19.5"
  end

  test "stale cache does not keep dirty git marker when daemon is not running" do
    _ = Rune.Daemon.stop()

    base = System.tmp_dir!()
    dir = Path.join(base, "rune-clean-git-#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    System.cmd("git", ["init"], cd: dir)
    System.cmd("git", ["config", "user.email", "rune@example.com"], cd: dir)
    System.cmd("git", ["config", "user.name", "Rune Test"], cd: dir)
    File.write!(Path.join(dir, "README.md"), "demo")
    System.cmd("git", ["add", "README.md"], cd: dir)
    System.cmd("git", ["commit", "-m", "init"], cd: dir)

    cache_path = Rune.Prompt.Cache.cache_path()
    File.mkdir_p!(Path.dirname(cache_path))

    stale_cache = %{
      version: 1,
      snapshots: %{
        dir => %{
          git: %{branch: "main", dirty?: true, ahead: 0, behind: 0},
          collected_at_ms: System.system_time(:millisecond) - 20_000
        }
      }
    }

    File.write!(cache_path, :erlang.term_to_binary(stale_cache))

    context = Rune.Prompt.Context.capture_from_state(%{"cwd" => dir, "status" => 0, "duration_ms" => 0})

    assert context.git.branch in ["main", "master"]
    assert context.git.dirty == ""
  end

  test "style supports default terminal colors in addition to hex" do
    assert Rune.Style.paint("x", :red, :plain) == "x"
    assert Rune.Style.paint("x", :red, :ansi) == "\e[31mx\e[0m"
    assert Rune.Style.paint("x", :default, :ansi) == "\e[39mx\e[0m"
  end

  test "cli configure writes a preset config into HOME config dir" do
    path = Path.join(System.tmp_dir!(), "rune-config-#{System.unique_integer([:positive])}.exs")
    File.rm_rf!(path)
    previous_config = System.get_env("RUNE_CONFIG")

    try do
      System.put_env("RUNE_CONFIG", path)

      output =
        capture_io(fn ->
          assert :ok = Rune.CLI.main(["configure", "minimal"])
        end)

      assert output =~ "Wrote minimal config"
      assert File.exists?(path)
      assert File.read!(path) =~ "\"│ \" | cwd | \" on \"?git"
    after
      restore_env("RUNE_CONFIG", previous_config)
      File.rm_rf!(path)
    end
  end

  test "cli doctor reports next action for a broken config path" do
    path = Path.join(System.tmp_dir!(), "rune-broken-config-#{System.unique_integer([:positive])}.exs")
    previous_config = System.get_env("RUNE_CONFIG")

    try do
      System.put_env("RUNE_CONFIG", path)
      File.write!(path, "defmodule BrokenRuneConfig do\n  use Rune.Config\n  style :clean, fg: :red\nend\n")

      output =
        capture_io(fn ->
          assert :ok = Rune.CLI.main(["doctor", "zsh"])
        end)

      assert output =~ "Config load: error"
      assert output =~ "Action: fix the config or rewrite it with `rune configure default`"
    after
      restore_env("RUNE_CONFIG", previous_config)
      File.rm_rf!(path)
    end
  end

  defp restore_env(key, nil), do: System.delete_env(key)
  defp restore_env(key, value), do: System.put_env(key, value)
end
