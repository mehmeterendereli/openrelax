# Read-only duplicate scan for Windows PowerShell 5.1. Load after OpenRelax.Core.ps1.
function Find-OpenRelaxDuplicates {
    param(
        [Parameter(Mandatory)][string]$Root,
        [ValidateRange(1, 600)][int]$BudgetSec = 90,
        [scriptblock]$Cancel
    )

    $failed = @{ Status = 'Failed'; Rows = @(); Skipped = 0; TimedOut = $false; Cancelled = $false }
    $clock = [Diagnostics.Stopwatch]::StartNew()
    if ($Root -notmatch '^[A-Za-z]:[\\/]') { return $failed }
    try {
        $full = [IO.Path]::GetFullPath($Root)
        $volume = [IO.Path]::GetPathRoot($full)
        if (-not (Test-PathWithin $full $volume) -or $full.Substring($volume.Length).Contains(':')) { return $failed }
        if ($full.Length -gt $volume.Length) { $full = $full.TrimEnd('\') }
        if ([IO.DriveInfo]::new($volume).DriveType -notin @('Fixed', 'Removable', 'CDRom', 'Ram')) { return $failed }

        if (-not ('OpenRelax.DuplicateScanner' -as [type])) {
            try {
                Add-Type -ErrorAction Stop -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Security;
using System.Security.Cryptography;
using System.Text;
using Microsoft.Win32.SafeHandles;

namespace OpenRelax
{
    public sealed class DuplicateRow
    {
        public int Group { get; internal set; }
        public string Path { get; internal set; }
        public long Size { get; internal set; }
    }

    public sealed class DuplicateScanner
    {
        // Bound memory independently of the deadline, including very wide trees.
        private const int MaxEntries = 50000;
        private const int MaxFiles = 25000;
        private const int MaxDepth = 128;
        private const int MaxRows = 4000;
        private const uint DirectoryAttribute = 0x10;
        // ReparsePoint, Offline, RecallOnOpen, RecallOnDataAccess.
        private const uint UnsafeAttributes = 0x400 | 0x1000 | 0x40000 | 0x400000;
        private const uint ReadAttributes = 0x80;
        private const uint ReadData = 0x80000000;
        private const uint OpenExisting = 3;
        // BackupSemantics (directories), OpenReparsePoint, OpenNoRecall.
        private const uint SafeOpenFlags = 0x02000000 | 0x00200000 | 0x00100000;

        [StructLayout(LayoutKind.Sequential)]
        private struct FileTime
        {
            public uint Low;
            public uint High;
            public long Value { get { return ((long)High << 32) | Low; } }
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct FileInformation
        {
            public uint Attributes;
            public FileTime Creation;
            public FileTime Access;
            public FileTime Write;
            public uint Volume;
            public uint SizeHigh;
            public uint SizeLow;
            public uint Links;
            public uint IndexHigh;
            public uint IndexLow;
            public long Size { get { return ((long)SizeHigh << 32) | SizeLow; } }
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct FileIdentity
        {
            public ulong Volume;
            public ulong Low;
            public ulong High;
        }

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern SafeFileHandle CreateFile(string path, uint access, FileShare share,
            IntPtr security, uint creation, uint flags, IntPtr template);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool GetFileInformationByHandle(SafeFileHandle handle, out FileInformation info);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool GetFileInformationByHandleEx(SafeFileHandle handle, int infoClass,
            out FileIdentity identity, uint size);

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern uint QueryDosDevice(string device, StringBuilder target, int capacity);

        private readonly Stopwatch clock;
        private readonly long budgetMs;
        private readonly Func<bool> cancel;
        private readonly SortedDictionary<long, List<FileInfo>> candidates = new SortedDictionary<long, List<FileInfo>>();
        private readonly HashSet<string> linkedFiles = new HashSet<string>(StringComparer.Ordinal);
        private readonly List<DuplicateRow> rows = new List<DuplicateRow>();
        private int files;
        private int entries;
        private int group;
        private long nextCancelMs;
        private bool workLimit;
        private bool rowLimit;

        public string Status { get; private set; }
        public DuplicateRow[] Rows { get { return rows.ToArray(); } }
        public int Skipped { get; private set; }
        public bool TimedOut { get; private set; }
        public bool Cancelled { get; private set; }

        private DuplicateScanner(Stopwatch clock, int budgetSec, Func<bool> cancel)
        {
            this.clock = clock;
            budgetMs = budgetSec * 1000L;
            this.cancel = cancel;
            Status = "Failed";
        }

        public static DuplicateScanner Scan(string root, Stopwatch clock, int budgetSec, Func<bool> cancel)
        {
            var scanner = new DuplicateScanner(clock, budgetSec, cancel);
            var target = new StringBuilder(32768);
            string drive = Path.GetPathRoot(root).TrimEnd('\\');
            // Reject drive-letter aliases such as SUBST that could hide an unchecked ancestor.
            if (QueryDosDevice(drive, target, target.Capacity) == 0 ||
                !target.ToString().StartsWith(@"\Device\", StringComparison.OrdinalIgnoreCase))
                return scanner;

            try
            {
                if (!scanner.ShouldStop())
                {
                    using (var locked = new DirectoryLocks(root))
                        scanner.Walk(root, 0);
                    scanner.HashCandidates();
                }
                scanner.Status = scanner.Skipped > 0 || scanner.TimedOut || scanner.Cancelled ||
                    scanner.workLimit || scanner.rowLimit ? "Partial" : "Success";
            }
            catch (IOException) { }
            catch (UnauthorizedAccessException) { }
            catch (SecurityException) { }
            return scanner;
        }

        private bool ShouldStop()
        {
            if (Cancelled || TimedOut)
                return true;
            if (cancel != null && clock.ElapsedMilliseconds >= nextCancelMs)
            {
                Cancelled = cancel();
                nextCancelMs = clock.ElapsedMilliseconds + 50;
            }
            TimedOut = !Cancelled && clock.ElapsedMilliseconds >= budgetMs;
            return Cancelled || TimedOut;
        }

        private static FileInformation Inspect(SafeFileHandle handle, bool directory)
        {
            FileInformation info;
            if (handle.IsInvalid || !GetFileInformationByHandle(handle, out info) ||
                (info.Attributes & UnsafeAttributes) != 0 ||
                ((info.Attributes & DirectoryAttribute) != 0) != directory)
                throw new IOException("Could not inspect an ordinary local entry.");
            return info;
        }

        private static SafeFileHandle OpenPath(string path, uint access)
        {
            // Keep the final component from resolving a link, and prevent replacement
            // by rename while the handle is open. Read only after verifying attributes.
            return CreateFile(@"\\?\" + path, access, FileShare.Read, IntPtr.Zero,
                OpenExisting, SafeOpenFlags, IntPtr.Zero);
        }

        private static SafeFileHandle LockDirectory(string path)
        {
            SafeFileHandle handle = OpenPath(path, ReadAttributes);
            try { Inspect(handle, true); }
            catch { handle.Dispose(); throw; }
            return handle;
        }

        private sealed class DirectoryLocks : IDisposable
        {
            private readonly Stack<SafeFileHandle> handles = new Stack<SafeFileHandle>();

            public DirectoryLocks(string path)
            {
                var ancestors = new Stack<string>();
                for (string directory = path; directory != null; directory = Path.GetDirectoryName(directory))
                    ancestors.Push(directory);
                try
                {
                    // Validate top-down and retain ancestor handles until the access completes.
                    while (ancestors.Count > 0)
                        handles.Push(LockDirectory(ancestors.Pop()));
                }
                catch { Dispose(); throw; }
            }

            public void Dispose()
            {
                while (handles.Count > 0)
                    handles.Pop().Dispose();
            }
        }

        private void Walk(string directory, int depth)
        {
            try
            {
                using (var iterator = new DirectoryInfo(directory).EnumerateFileSystemInfos().GetEnumerator())
                {
                    while (!ShouldStop() && !workLimit && iterator.MoveNext())
                    {
                        if (++entries > MaxEntries)
                        {
                            workLimit = true;
                            break;
                        }

                        var entry = iterator.Current;
                        if (((uint)entry.Attributes & UnsafeAttributes) != 0)
                            Skipped++;
                        else if (entry is DirectoryInfo)
                            WalkChild(entry.FullName, depth + 1);
                        else if (entry is FileInfo)
                            Retain((FileInfo)entry);
                    }
                }
            }
            catch (IOException) { if (depth == 0) throw; Skipped++; }
            catch (UnauthorizedAccessException) { if (depth == 0) throw; Skipped++; }
            catch (SecurityException) { if (depth == 0) throw; Skipped++; }
        }

        private void WalkChild(string path, int depth)
        {
            if (depth > MaxDepth)
            {
                Skipped++;
                return;
            }
            try { using (LockDirectory(path)) Walk(path, depth); }
            catch (IOException) { Skipped++; }
            catch (UnauthorizedAccessException) { Skipped++; }
            catch (SecurityException) { Skipped++; }
        }

        private void Retain(FileInfo file)
        {
            if (files == MaxFiles)
            {
                workLimit = true;
                return;
            }
            List<FileInfo> bucket;
            if (!candidates.TryGetValue(file.Length, out bucket))
            {
                bucket = new List<FileInfo>();
                candidates.Add(file.Length, bucket);
            }
            bucket.Add(file);
            files++;
        }

        private void HashCandidates()
        {
            var buffer = new byte[256 * 1024];
            foreach (var size in candidates)
            {
                if (ShouldStop() || rowLimit)
                    break;
                if (size.Value.Count < 2)
                    continue;

                var hashes = new Dictionary<string, List<FileInfo>>(StringComparer.Ordinal);
                foreach (var file in size.Value)
                {
                    if (ShouldStop())
                        break;
                    string hash = HashFile(file, size.Key, buffer);
                    if (hash == null)
                        continue;

                    List<FileInfo> copies;
                    if (!hashes.TryGetValue(hash, out copies))
                    {
                        copies = new List<FileInfo>();
                        hashes.Add(hash, copies);
                    }
                    copies.Add(file);
                }
                foreach (var copies in hashes.Values)
                    if (copies.Count >= 2)
                        RecordGroup(copies, size.Key);
            }
        }

        private string HashFile(FileInfo file, long size, byte[] buffer)
        {
            try
            {
                using (var locked = new DirectoryLocks(file.DirectoryName))
                using (SafeFileHandle metadata = OpenPath(file.FullName, ReadAttributes))
                {
                    var before = Inspect(metadata, false);
                    if (before.Size != size || before.Write.Value != file.LastWriteTimeUtc.ToFileTimeUtc())
                        throw new IOException("Candidate changed since enumeration.");

                    string identity = null;
                    if (before.Links > 1)
                    {
                        FileIdentity id;
                        // FileIdInfo preserves the full 128-bit ID on ReFS and NTFS.
                        if (!GetFileInformationByHandleEx(metadata, 18, out id, (uint)Marshal.SizeOf(typeof(FileIdentity))))
                            throw new IOException("Could not verify a multiply linked file.");
                        identity = id.Volume.ToString("x16") + id.High.ToString("x16") + id.Low.ToString("x16");
                        if (linkedFiles.Contains(identity))
                            return null;
                    }

                    string hash = HashContent(file.FullName, before, buffer);
                    if (hash != null && identity != null)
                        linkedFiles.Add(identity);
                    return hash;
                }
            }
            catch (IOException) { Skipped++; }
            catch (UnauthorizedAccessException) { Skipped++; }
            catch (SecurityException) { Skipped++; }
            return null;
        }

        private string HashContent(string path, FileInformation before, byte[] buffer)
        {
            using (SafeFileHandle handle = OpenPath(path, ReadData))
            {
                Inspect(handle, false);
                using (var stream = new FileStream(handle, FileAccess.Read, buffer.Length, false))
                using (var sha = SHA256.Create())
                {
                    int read;
                    long total = 0;
                    while (!ShouldStop() && (read = stream.Read(buffer, 0, buffer.Length)) > 0)
                    {
                        total += read;
                        if (total > before.Size)
                            throw new IOException("Candidate grew during hashing.");
                        sha.TransformBlock(buffer, 0, read, buffer, 0);
                    }
                    if (ShouldStop())
                        return null;

                    var after = Inspect(handle, false);
                    if (total != before.Size || after.Size != before.Size ||
                        after.Write.Value != before.Write.Value || after.Links != before.Links)
                        throw new IOException("Candidate changed during hashing.");
                    sha.TransformFinalBlock(buffer, 0, 0);
                    return Convert.ToBase64String(sha.Hash);
                }
            }
        }

        private void RecordGroup(List<FileInfo> copies, long size)
        {
            int count = Math.Min(copies.Count, MaxRows - rows.Count);
            rowLimit |= count < copies.Count;
            if (count < 2)
                return;
            group++;
            for (int index = 0; index < count; index++)
                rows.Add(new DuplicateRow { Group = group, Size = size, Path = copies[index].FullName });
        }
    }
}
'@
            } catch {
                if (-not ('OpenRelax.DuplicateScanner' -as [type])) { throw }
            }
        }

        $cancelCheck = $null
        if ($Cancel) { $cancelCheck = [Func[bool]]{ [bool](& $Cancel) } }
        $scan = [OpenRelax.DuplicateScanner]::Scan($full, $clock, $BudgetSec, $cancelCheck)
        return @{
            Status = $scan.Status
            Rows = $scan.Rows
            Skipped = $scan.Skipped
            TimedOut = $scan.TimedOut
            Cancelled = $scan.Cancelled
        }
    } catch {
        return $failed
    }
}
