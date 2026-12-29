// updater-helper: Velopack update bridge for the AHK-based minimize-to-tray app.
//
// CLI:
//   updater-helper.exe check <result-file>
//       Is there a newer release?
//   updater-helper.exe download <result-file> <version>
//       Download <version>, the release the user was shown. The app keeps running meanwhile.
//   updater-helper.exe apply <app-pid> <result-file>
//       Wait for the app to exit, install the downloaded release and restart the app. When that
//       cannot even be started, start the app again as it was, with /updatefailed so that it says so.
//
// They answer in <result-file> (UTF-8, put in place whole just before exiting; apply only an error):
//   line 1   ok     check: a newer release exists; download: it is ready to apply
//            none   there is no newer release
//            newer  download: a release newer than <version> came out; nothing was downloaded
//            error  see the message
//   line 2   the version (ok, newer)
//   line 3.. the release notes (ok, newer) or the message (error)
// They make its folder when it is missing, and delete answers in it that are older than a day.
//
// A file rather than stdout: the app can poll for it instead of blocking on a pipe, and stdout of
// a process with no console is written in the ANSI code page, which loses characters.

using System.ComponentModel;
using System.Diagnostics;
using System.Text;
using Velopack;
using Velopack.Sources;

namespace MinimizeToTray.UpdaterHelper;

internal static class Program
{
    private const string RepoUrl = "https://github.com/bilbospocketses/minimize-to-tray";
    private const string MainExe = "minimize-to-tray.exe";

    // No answer from GitHub for this long counts as offline.
    private static readonly TimeSpan CheckLimit = TimeSpan.FromMinutes(2);

    // A download is given up when it reports no progress for this long. Velopack reports every 3
    // percent, about 400 KB of our package, so only a line slower than 1 KB/s is cut off.
    private static readonly TimeSpan DownloadStallLimit = TimeSpan.FromMinutes(10);

    private static async Task<int> Main(string[] args)
    {
        // Required Velopack initialization hook. By default it would also install any release that
        // is already downloaded, so a plain check could close and replace the running app.
        VelopackApp.Build().SetAutoApplyOnStartup(false).Run();

        return args switch
        {
            ["check", var resultFile]                 => await CheckAsync(resultFile),
            ["download", var resultFile, var version] => await DownloadAsync(resultFile, version),
            ["apply", var pid, var resultFile] when int.TryParse(pid, out var appPid) => await ApplyAsync(appPid, resultFile),
            _ => Usage(),
        };
    }

    private static UpdateManager CreateManager() =>
        new(new GithubSource(RepoUrl, accessToken: null, prerelease: false));

    private static async Task<int> CheckAsync(string resultFile)
    {
        try
        {
            var info = await CreateManager().CheckForUpdatesAsync().WaitAsync(CheckLimit);
            WriteRelease(resultFile, info is null ? "none" : "ok", info);
            return 0;
        }
        catch (Exception ex)
        {
            return WriteError(resultFile, ex);
        }
    }

    private static async Task<int> DownloadAsync(string resultFile, string version)
    {
        try
        {
            var manager = CreateManager();
            var info = await manager.CheckForUpdatesAsync().WaitAsync(CheckLimit);
            if (info is null || info.TargetFullRelease.Version.ToString() != version)
            {
                WriteRelease(resultFile, info is null ? "none" : "newer", info);
                return 0;
            }

            using var stalled = new CancellationTokenSource(DownloadStallLimit);
            try
            {
                await manager.DownloadUpdatesAsync(info, _ => stalled.CancelAfter(DownloadStallLimit), stalled.Token);
            }
            catch (OperationCanceledException) when (stalled.IsCancellationRequested)
            {
                throw new TimeoutException("The download stopped making progress.");
            }
            WriteRelease(resultFile, "ok", info);
            return 0;
        }
        catch (Exception ex)
        {
            return WriteError(resultFile, ex);
        }
    }

    private static async Task<int> ApplyAsync(int appPid, string resultFile)
    {
        try
        {
            // The app restores its hidden windows as it exits. Velopack ends whatever still runs
            // from the install folder, so let the app finish first.
            await WaitForExitAsync(appPid);
            var manager = CreateManager();
            var release = manager.UpdatePendingRestart
                ?? throw new InvalidOperationException("no downloaded release to apply");
            manager.ApplyUpdatesAndRestart(release);
            return 0;   // not reached: ApplyUpdatesAndRestart ends this process
        }
        catch (Exception ex)
        {
            try
            {
                WriteError(resultFile, ex);
            }
            catch (Exception)
            {
                // The reason is only for the app's log. The app has to come back without it, too.
            }
            Process.Start(new ProcessStartInfo(Path.Combine(AppContext.BaseDirectory, MainExe), "/updatefailed") { UseShellExecute = true });
            return 1;
        }
    }

    private static async Task WaitForExitAsync(int pid)
    {
        try
        {
            using var app = Process.GetProcessById(pid);
            await app.WaitForExitAsync().WaitAsync(TimeSpan.FromSeconds(30));
        }
        catch (ArgumentException)
        {
            // already gone
        }
        catch (Win32Exception ex) when (ex.NativeErrorCode == 5)
        {
            // ERROR_ACCESS_DENIED: an app with administrator rights that this process does not have. It
            // does not run from the install folder, so there is nothing to wait for.
        }
        catch (TimeoutException)
        {
            // Stuck on exit: Velopack ends it, and the next start rescues its hidden windows.
        }
    }

    private static void WriteRelease(string resultFile, string status, UpdateInfo? info) =>
        WriteResult(resultFile, status, info?.TargetFullRelease.Version.ToString() ?? "", info?.TargetFullRelease.NotesMarkdown ?? "");

    private static int WriteError(string resultFile, Exception ex)
    {
        WriteResult(resultFile, "error", "", ex.Message);
        return 1;
    }

    private static void WriteResult(string resultFile, string status, string version, string text)
    {
        // An app with administrator rights writes and deletes nothing in this folder, so that is done here.
        var folder = Directory.CreateDirectory(Path.GetDirectoryName(Path.GetFullPath(resultFile))!);
        DeleteOldAnswers(folder);
        var temp = resultFile + ".tmp";
        File.WriteAllText(temp, $"{status}\n{version}\n{text}", new UTF8Encoding(encoderShouldEmitUTF8Identifier: false));
        File.Move(temp, resultFile, overwrite: true);
    }

    // A younger one can belong to a check that another copy of the app is making now.
    private static void DeleteOldAnswers(DirectoryInfo folder)
    {
        try
        {
            foreach (var answer in folder.EnumerateFiles("update-*.txt").Where(f => f.LastWriteTimeUtc < DateTime.UtcNow.AddDays(-1)))
                answer.Delete();
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            // Not worth failing for: the next answer tries again.
        }
    }

    private static int Usage()
    {
        Console.Error.WriteLine("Usage: updater-helper.exe check <result-file> | download <result-file> <version> | apply <app-pid> <result-file>");
        return 2;
    }
}
