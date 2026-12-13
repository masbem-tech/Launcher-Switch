@echo off
setlocal
cd /d "%~dp0"
set "LAUNCHER_BAT_PATH=%~f0"
set "LAUNCHER_ROOT_DIR=%~dp0"
set "LAUNCHER_GUI_EXE=%~dp0Launcher_kompilasi.exe"
set "LAUNCH_AFTER=0"
set "NO_PAUSE=0"

for %%A in (%*) do (
    if /i "%%~A"=="--launch" set "LAUNCH_AFTER=1"
    if /i "%%~A"=="/launch" set "LAUNCH_AFTER=1"
    if /i "%%~A"=="--no-pause" set "NO_PAUSE=1"
    if /i "%%~A"=="/no-pause" set "NO_PAUSE=1"
)

echo ============================================================
echo   Kompilasi Ulang GUI Compiler Switch: Launcher_kompilasi.exe
echo ============================================================
echo.

powershell.exe -STA -NoProfile -ExecutionPolicy Bypass -Command "$code = [System.IO.File]::ReadAllText($env:LAUNCHER_BAT_PATH, [System.Text.Encoding]::UTF8); $marker = '<#PS_GUI_START' + '#>'; $idx = $code.IndexOf($marker); if ($idx -ge 0) { Invoke-Expression $code.Substring($idx + $marker.Length) }"
set "EXIT_CODE=%errorlevel%"

if "%NO_PAUSE%"=="0" pause
exit /b %EXIT_CODE%

<#PS_GUI_START#>
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

try {
    $csharpSource = @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Windows.Forms;

namespace SwitchLauncherCompiler
{
    public class LangItem
    {
        public string Display { get; set; }
        public ushort LangId { get; set; }
        public LangItem(string display, ushort langId)
        {
            Display = display;
            LangId = langId;
        }
        public override string ToString() { return Display; }
    }

    public enum SwitchSourceMode
    {
        PortableGames,
        RootGames,
        CustomPath
    }

    public static class NativeMethods
    {
        [DllImport("user32.dll")]
        public static extern bool SetProcessDPIAware();

        [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
        public static extern IntPtr BeginUpdateResource(string pFileName, bool bDeleteExistingResources);

        [DllImport("kernel32.dll", SetLastError = true)]
        public static extern bool UpdateResource(IntPtr hUpdate, IntPtr lpType, IntPtr lpName, ushort wLanguage, byte[] lpData, uint cbData);

        [DllImport("kernel32.dll", SetLastError = true)]
        public static extern bool EndUpdateResource(IntPtr hUpdate, bool fDiscard);

        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        public static extern uint PrivateExtractIcons(string lpszFile, int nIconIndex, int cxIcon, int cyIcon, IntPtr[] phicon, uint[] piconid, uint nIcons, uint flags);

        [DllImport("user32.dll")]
        public static extern bool DestroyIcon(IntPtr hIcon);
    }

    public static class IconHelper
    {
        public static readonly int[] MultiResSizes = new int[] { 16, 24, 32, 48, 64, 128, 256 };

        private static byte[] EncodeBmpDibEntry(Bitmap bmp)
        {
            int w = bmp.Width;
            int h = bmp.Height;
            int andStride = ((w + 31) / 32) * 4;
            int xorSize = w * h * 4;
            int andSize = andStride * h;

            BitmapData bd = bmp.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
            try
            {
                int stride = Math.Abs(bd.Stride);
                byte[] pixels = new byte[stride * h];
                Marshal.Copy(bd.Scan0, pixels, 0, pixels.Length);

                using (MemoryStream ms = new MemoryStream())
                using (BinaryWriter bw = new BinaryWriter(ms))
                {
                    bw.Write((uint)40);
                    bw.Write((int)w);
                    bw.Write((int)(h * 2));
                    bw.Write((ushort)1);
                    bw.Write((ushort)32);
                    bw.Write((uint)0);
                    bw.Write((uint)(xorSize + andSize));
                    bw.Write((int)0);
                    bw.Write((int)0);
                    bw.Write((uint)0);
                    bw.Write((uint)0);

                    for (int y = h - 1; y >= 0; y--)
                    {
                        int rowOffset = y * stride;
                        bw.Write(pixels, rowOffset, w * 4);
                    }

                    byte[] andRow = new byte[andStride];
                    for (int y = h - 1; y >= 0; y--)
                    {
                        Array.Clear(andRow, 0, andRow.Length);
                        int rowOffset = y * stride;
                        for (int x = 0; x < w; x++)
                        {
                            byte alpha = pixels[rowOffset + (x * 4) + 3];
                            if (alpha == 0)
                            {
                                andRow[x >> 3] |= (byte)(0x80 >> (x & 7));
                            }
                        }
                        bw.Write(andRow);
                    }
                    return ms.ToArray();
                }
            }
            finally
            {
                bmp.UnlockBits(bd);
            }
        }

        public static void ConvertImageToMultiResIco(string imagePath, string icoOutputPath)
        {
            using (Image src = LoadSourceImage(imagePath))
            {
                List<byte[]> payloads = new List<byte[]>();
                foreach (int size in MultiResSizes)
                {
                    using (Bitmap bmp = new Bitmap(size, size, PixelFormat.Format32bppArgb))
                    {
                        using (Graphics g = Graphics.FromImage(bmp))
                        {
                            g.Clear(Color.Transparent);
                            g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                            g.SmoothingMode = SmoothingMode.HighQuality;
                            g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                            g.CompositingQuality = CompositingQuality.HighQuality;

                            float ratio = Math.Min((float)size / src.Width, (float)size / src.Height);
                            int w = Math.Max(1, (int)Math.Round(src.Width * ratio));
                            int h = Math.Max(1, (int)Math.Round(src.Height * ratio));
                            int x = (size - w) / 2;
                            int y = (size - h) / 2;
                            g.DrawImage(src, x, y, w, h);
                        }

                        if (size <= 48)
                        {
                            payloads.Add(EncodeBmpDibEntry(bmp));
                        }
                        else
                        {
                            using (MemoryStream ms = new MemoryStream())
                            {
                                bmp.Save(ms, ImageFormat.Png);
                                payloads.Add(ms.ToArray());
                            }
                        }
                    }
                }

                using (FileStream fs = new FileStream(icoOutputPath, FileMode.Create, FileAccess.Write))
                using (BinaryWriter bw = new BinaryWriter(fs))
                {
                    bw.Write((ushort)0);
                    bw.Write((ushort)1);
                    bw.Write((ushort)MultiResSizes.Length);

                    int offset = 6 + (16 * MultiResSizes.Length);
                    for (int i = 0; i < MultiResSizes.Length; i++)
                    {
                        int s = MultiResSizes[i];
                        bw.Write((byte)(s >= 256 ? 0 : s));
                        bw.Write((byte)(s >= 256 ? 0 : s));
                        bw.Write((byte)0);
                        bw.Write((byte)0);
                        bw.Write((ushort)1);
                        bw.Write((ushort)32);
                        bw.Write((uint)payloads[i].Length);
                        bw.Write((uint)offset);
                        offset += payloads[i].Length;
                    }

                    foreach (byte[] payload in payloads)
                    {
                        bw.Write(payload);
                    }
                }
            }
        }

        public static Image LoadSourceImage(string filePath)
        {
            string ext = (Path.GetExtension(filePath) ?? "").ToLowerInvariant();
            if (ext == ".ico")
            {
                IntPtr[] hIcons = new IntPtr[1];
                uint[] ids = new uint[1];
                uint count = NativeMethods.PrivateExtractIcons(filePath, 0, 256, 256, hIcons, ids, 1, 0);
                if (count > 0 && hIcons[0] != IntPtr.Zero)
                {
                    try
                    {
                        using (Icon ic = Icon.FromHandle(hIcons[0]))
                        {
                            return new Bitmap(ic.ToBitmap());
                        }
                    }
                    finally
                    {
                        NativeMethods.DestroyIcon(hIcons[0]);
                    }
                }
                using (Icon icFallback = new Icon(filePath, 256, 256))
                {
                    return new Bitmap(icFallback.ToBitmap());
                }
            }

            byte[] bytes = File.ReadAllBytes(filePath);
            using (MemoryStream ms = new MemoryStream(bytes))
            using (Image tmp = Image.FromStream(ms))
            {
                return new Bitmap(tmp);
            }
        }
    }

    public static class VersionResourceHelper
    {
        private static void Align4(BinaryWriter bw)
        {
            while (bw.BaseStream.Position % 4 != 0) bw.Write((byte)0);
        }

        private static byte[] BuildVersionBlock(string key, ushort type, byte[] valueBytes, List<byte[]> children)
        {
            using (MemoryStream ms = new MemoryStream())
            using (BinaryWriter bw = new BinaryWriter(ms))
            {
                bw.Write((ushort)0);
                bw.Write((ushort)(type == 1 ? (valueBytes.Length / 2) : valueBytes.Length));
                bw.Write(type);
                bw.Write(Encoding.Unicode.GetBytes(key + "\0"));
                Align4(bw);

                if (valueBytes != null && valueBytes.Length > 0)
                {
                    bw.Write(valueBytes);
                    Align4(bw);
                }

                if (children != null)
                {
                    foreach (byte[] child in children)
                    {
                        Align4(bw);
                        bw.Write(child);
                    }
                }

                byte[] result = ms.ToArray();
                ushort len = (ushort)result.Length;
                result[0] = (byte)(len & 0xFF);
                result[1] = (byte)((len >> 8) & 0xFF);
                return result;
            }
        }

        private static byte[] BuildStringEntry(string key, string val)
        {
            byte[] valBytes = Encoding.Unicode.GetBytes((val ?? "") + "\0");
            return BuildVersionBlock(key, 1, valBytes, null);
        }

        private static Version ParseNumericVersion(string input)
        {
            if (string.IsNullOrWhiteSpace(input)) return new Version(1, 0, 0, 0);
            Match m = Regex.Match(input.Trim(), @"(\d+)(?:\.(\d+))?(?:\.(\d+))?(?:\.(\d+))?");
            if (!m.Success) return new Version(1, 0, 0, 0);

            int major = ClampUShort(m.Groups[1].Value);
            int minor = m.Groups[2].Success ? ClampUShort(m.Groups[2].Value) : 0;
            int build = m.Groups[3].Success ? ClampUShort(m.Groups[3].Value) : 0;
            int rev   = m.Groups[4].Success ? ClampUShort(m.Groups[4].Value) : 0;
            return new Version(major, minor, build, rev);
        }

        private static int ClampUShort(string s)
        {
            int v;
            if (!int.TryParse(s, out v) || v < 0) return 0;
            return v > 65535 ? 65535 : v;
        }

        public static string NormalizeFourPartVersion(string input)
        {
            Version v = ParseNumericVersion(input);
            return string.Format("{0}.{1}.{2}.{3}", v.Major, v.Minor, v.Build, v.Revision);
        }

        public static void UpdateExeVersionInfo(
            string exePath,
            ushort langId,
            string fileDescription,
            string fileVersion,
            string productName,
            string productVersion,
            string copyright,
            string companyName,
            string originalFilename,
            string comments)
        {
            Version fv = ParseNumericVersion(fileVersion);
            uint fvMS = (uint)((fv.Major << 16) | (fv.Minor & 0xFFFF));
            uint fvLS = (uint)((fv.Build << 16) | (fv.Revision & 0xFFFF));

            Version pv = ParseNumericVersion(string.IsNullOrWhiteSpace(productVersion) ? fileVersion : productVersion);
            uint pvMS = (uint)((pv.Major << 16) | (pv.Minor & 0xFFFF));
            uint pvLS = (uint)((pv.Build << 16) | (pv.Revision & 0xFFFF));

            byte[] fixedInfo;
            using (MemoryStream ms = new MemoryStream())
            using (BinaryWriter bw = new BinaryWriter(ms))
            {
                bw.Write((uint)0xFEEF04BD);
                bw.Write((uint)0x00010000);
                bw.Write(fvMS);
                bw.Write(fvLS);
                bw.Write(pvMS);
                bw.Write(pvLS);
                bw.Write((uint)0x3F);
                bw.Write((uint)0);
                bw.Write((uint)0x00040004);
                bw.Write((uint)0x00000001);
                bw.Write((uint)0);
                bw.Write((uint)0);
                bw.Write((uint)0);
                fixedInfo = ms.ToArray();
            }

            string langCp = string.Format("{0:X4}04B0", langId);
            var stringEntries = new List<byte[]>
            {
                BuildStringEntry("Comments", comments ?? ""),
                BuildStringEntry("CompanyName", companyName ?? ""),
                BuildStringEntry("FileDescription", fileDescription ?? ""),
                BuildStringEntry("FileVersion", string.IsNullOrWhiteSpace(fileVersion) ? "1.0.0.0" : fileVersion.Trim()),
                BuildStringEntry("InternalName", originalFilename ?? ""),
                BuildStringEntry("LegalCopyright", copyright ?? ""),
                BuildStringEntry("OriginalFilename", originalFilename ?? ""),
                BuildStringEntry("ProductName", productName ?? ""),
                BuildStringEntry("ProductVersion", string.IsNullOrWhiteSpace(productVersion) ? "1.0.0.0" : productVersion.Trim())
            };

            byte[] stringTable = BuildVersionBlock(langCp, 1, new byte[0], stringEntries);
            byte[] stringFileInfo = BuildVersionBlock("StringFileInfo", 1, new byte[0], new List<byte[]> { stringTable });

            byte[] transVal = new byte[4];
            transVal[0] = (byte)(langId & 0xFF);
            transVal[1] = (byte)((langId >> 8) & 0xFF);
            transVal[2] = 0xB0;
            transVal[3] = 0x04;
            byte[] varEntry = BuildVersionBlock("Translation", 0, transVal, null);
            byte[] varFileInfo = BuildVersionBlock("VarFileInfo", 1, new byte[0], new List<byte[]> { varEntry });

            byte[] vsVersionInfo = BuildVersionBlock("VS_VERSION_INFO", 0, fixedInfo, new List<byte[]> { stringFileInfo, varFileInfo });

            int maxRetries = 6;
            for (int attempt = 1; attempt <= maxRetries; attempt++)
            {
                IntPtr hUpdate = NativeMethods.BeginUpdateResource(exePath, false);
                if (hUpdate == IntPtr.Zero)
                {
                    int err = Marshal.GetLastWin32Error();
                    if (attempt < maxRetries && (err == 5 || err == 32))
                    {
                        Thread.Sleep(200);
                        continue;
                    }
                    throw new Exception("BeginUpdateResource gagal (Win32 Error " + err + ").");
                }

                bool discard = true;
                try
                {
                    if (langId != 0)
                    {
                        NativeMethods.UpdateResource(hUpdate, (IntPtr)16, (IntPtr)1, 0, null, 0);
                    }
                    if (!NativeMethods.UpdateResource(hUpdate, (IntPtr)16, (IntPtr)1, langId, vsVersionInfo, (uint)vsVersionInfo.Length))
                    {
                        int err = Marshal.GetLastWin32Error();
                        throw new Exception("UpdateResource gagal (Win32 Error " + err + ").");
                    }
                    discard = false;
                }
                finally
                {
                    if (!NativeMethods.EndUpdateResource(hUpdate, discard))
                    {
                        int err = Marshal.GetLastWin32Error();
                        if (!discard && (attempt >= maxRetries || (err != 5 && err != 32)))
                        {
                            throw new Exception("EndUpdateResource gagal (Win32 Error " + err + ").");
                        }
                    }
                }

                if (!discard) break;
                Thread.Sleep(200);
            }
        }
    }

    public static class PresetConfig
    {
        private static string ConfigPath
        {
            get
            {
                string dir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "SwitchLauncherCompiler");
                return Path.Combine(dir, "settings.ini");
            }
        }

        public static Dictionary<string, string> Load()
        {
            var dict = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            try
            {
                if (!File.Exists(ConfigPath)) return dict;
                foreach (string line in File.ReadAllLines(ConfigPath, Encoding.UTF8))
                {
                    int eq = line.IndexOf('=');
                    if (eq > 0)
                    {
                        string k = line.Substring(0, eq).Trim();
                        string v = line.Substring(eq + 1);
                        dict[k] = v;
                    }
                }
            }
            catch { }
            return dict;
        }

        public static void Save(Dictionary<string, string> dict)
        {
            try
            {
                string path = ConfigPath;
                string dir = Path.GetDirectoryName(path);
                if (!Directory.Exists(dir)) Directory.CreateDirectory(dir);
                var sb = new StringBuilder();
                foreach (var kv in dict)
                {
                    sb.Append(kv.Key).Append('=').AppendLine((kv.Value ?? "").Replace("\r", "").Replace("\n", " "));
                }
                File.WriteAllText(path, sb.ToString(), Encoding.UTF8);
            }
            catch { }
        }
    }

    public static class SwitchCompilerCore
    {
        public static readonly string[] GameExtensions = new string[] { ".nsp", ".xci", ".nro", ".nca", ".nso" };

        private static readonly Regex GamePathRegex = new Regex(
            @"(string\s+gamePath\s*=\s*Path\.Combine\s*\(\s*baseDir\s*,\s*)@?""[^""]*""(\s*\)\s*;)",
            RegexOptions.Multiline);

        private static readonly Regex ArgsLineRegex = new Regex(
            @"startInfo\.Arguments\s*=\s*string\.Format\s*\(\s*""\\""\{0\}\\""[^""]*""\s*,\s*gamePath\s*\)\s*;",
            RegexOptions.Multiline);

        private static readonly Regex GamepadUsingHeaderRegex = new Regex(
            @"using\s*\(\s*Process\s+emuProcess\s*=\s*Process\.Start\s*\(\s*startInfo\s*\)\s*\)",
            RegexOptions.Multiline);

        public static string FindCscPath()
        {
            string csc64 = @"C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe";
            if (File.Exists(csc64)) return csc64;
            string csc32 = @"C:\Windows\Microsoft.NET\Framework\v4.0.30319\csc.exe";
            if (File.Exists(csc32)) return csc32;
            return null;
        }

        public static bool IsSwitchGameFile(string filePath)
        {
            string ext = (Path.GetExtension(filePath) ?? "").ToLowerInvariant();
            return Array.IndexOf(GameExtensions, ext) >= 0;
        }

        public static string GetEmbeddedTemplate()
        {
            return string.Join("\r\n", new string[]
            {
                "using System;",
                "using System.Diagnostics;",
                "using System.IO;",
                "using System.Runtime.InteropServices;",
                "using System.Threading;",
                "using System.Windows.Forms;",
                "",
                "class RyujinxLauncher",
                "{",
                "    [StructLayout(LayoutKind.Sequential)]",
                "    struct XINPUT_GAMEPAD",
                "    {",
                "        public ushort wButtons;",
                "        public byte bLeftTrigger;",
                "        public byte bRightTrigger;",
                "        public short sThumbLX;",
                "        public short sThumbLY;",
                "        public short sThumbRX;",
                "        public short sThumbRY;",
                "    }",
                "",
                "    [StructLayout(LayoutKind.Sequential)]",
                "    struct XINPUT_STATE",
                "    {",
                "        public uint dwPacketNumber;",
                "        public XINPUT_GAMEPAD Gamepad;",
                "    }",
                "",
                "    [DllImport(\"xinput9_1_0.dll\")]",
                "    private static extern uint XInputGetState(uint dwUserIndex, ref XINPUT_STATE pState);",
                "",
                "    private const ushort BUTTON_START = 0x0010;",
                "    private const ushort BUTTON_SELECT = 0x0020;",
                "    private const ushort COMBO_QUIT = BUTTON_START | BUTTON_SELECT;",
                "",
                "    static void Main()",
                "    {",
                "        string baseDir = AppDomain.CurrentDomain.BaseDirectory;",
                "        string ryujinxPath = Path.Combine(baseDir, \"Ryujinx.exe\");",
                "        string gamePath = Path.Combine(baseDir, @\"portable\\games\\MyContent.nsp\");",
                "",
                "        if (!File.Exists(ryujinxPath) || !File.Exists(gamePath))",
                "        {",
                "            MessageBox.Show(\"File Ryujinx.exe atau game Nintendo Switch tidak ditemukan.\", \"Launcher Error\", MessageBoxButtons.OK, MessageBoxIcon.Error);",
                "            return;",
                "        }",
                "",
                "        ProcessStartInfo startInfo = new ProcessStartInfo();",
                "        startInfo.FileName = ryujinxPath;",
                "        startInfo.Arguments = string.Format(\"\\\"{0}\\\"\", gamePath);",
                "        startInfo.WorkingDirectory = baseDir;",
                "        startInfo.UseShellExecute = false;",
                "",
                "        try",
                "        {",
                "            using (Process emuProcess = Process.Start(startInfo))",
                "            {",
                "                XINPUT_STATE state = new XINPUT_STATE();",
                "                while (!emuProcess.HasExited)",
                "                {",
                "                    if (XInputGetState(0, ref state) == 0)",
                "                    {",
                "                        if ((state.Gamepad.wButtons & COMBO_QUIT) == COMBO_QUIT)",
                "                        {",
                "                            emuProcess.Kill();",
                "                            break;",
                "                        }",
                "                    }",
                "                    Thread.Sleep(100);",
                "                }",
                "            }",
                "        }",
                "        catch (Exception ex)",
                "        {",
                "            MessageBox.Show(\"Gagal menjalankan Ryujinx:\\n\" + ex.Message, \"Launcher Error\", MessageBoxButtons.OK, MessageBoxIcon.Error);",
                "        }",
                "    }",
                "}"
            });
        }

        public static string GetTemplateSource(string customTemplatePath)
        {
            if (!string.IsNullOrWhiteSpace(customTemplatePath) && File.Exists(customTemplatePath))
            {
                return File.ReadAllText(customTemplatePath, Encoding.UTF8);
            }
            return GetEmbeddedTemplate();
        }

        public static string ValidateGameInput(SwitchSourceMode mode, string rawInput)
        {
            if (string.IsNullOrWhiteSpace(rawInput))
            {
                if (mode == SwitchSourceMode.CustomPath) return "Path relatif file game Switch tidak boleh kosong.";
                return "Nama file game Switch (misal MyContent.nsp) tidak boleh kosong.";
            }
            if (rawInput.Contains(".."))
            {
                return "Path/nama file game tidak boleh mengandung '..'.";
            }
            char[] forbidden = mode == SwitchSourceMode.CustomPath
                ? new char[] { '<', '>', '"', '|', '?', '*' }
                : new char[] { '<', '>', ':', '"', '/', '|', '?', '*' };
            foreach (char c in rawInput)
            {
                if (Array.IndexOf(forbidden, c) >= 0 || c < 32)
                {
                    return string.Format("Input mengandung karakter terlarang Windows: '{0}'", c);
                }
            }
            return null;
        }

        public static string ValidateOutputFileName(string outputExeInput)
        {
            if (string.IsNullOrWhiteSpace(outputExeInput))
            {
                return "Nama file output launcher.exe tidak boleh kosong.";
            }
            string fileName = Path.GetFileName(outputExeInput.Trim().Trim('"'));
            if (string.IsNullOrWhiteSpace(fileName))
            {
                return "Nama file output launcher.exe tidak valid.";
            }
            char[] invalidNameChars = Path.GetInvalidFileNameChars();
            foreach (char c in fileName)
            {
                if (Array.IndexOf(invalidNameChars, c) >= 0)
                {
                    return string.Format("Nama file output mengandung karakter terlarang Windows: '{0}'", c);
                }
            }
            return null;
        }

        public static string SanitizeFileName(string name)
        {
            if (string.IsNullOrWhiteSpace(name)) return "";
            string s = name.Replace(":", " -").Trim();
            char[] invalid = Path.GetInvalidFileNameChars();
            StringBuilder sb = new StringBuilder(s.Length);
            foreach (char c in s)
            {
                if (Array.IndexOf(invalid, c) < 0) sb.Append(c);
            }
            return Regex.Replace(sb.ToString(), @"\s+", " ").Trim();
        }

        public static string BuildRelativeGamePath(SwitchSourceMode mode, string input)
        {
            string clean = (input ?? "").Trim().Trim('"').Replace('/', '\\').TrimStart('\\');
            if (mode == SwitchSourceMode.PortableGames)
            {
                return @"portable\games\" + clean;
            }
            if (mode == SwitchSourceMode.RootGames)
            {
                return @"games\" + clean;
            }
            return clean;
        }

        public static bool TryDetectModeFromPath(string rawInput, string rootDir, out SwitchSourceMode mode, out string extracted)
        {
            mode = SwitchSourceMode.PortableGames;
            extracted = "";
            if (string.IsNullOrWhiteSpace(rawInput)) return false;

            string s = rawInput.Trim().Trim('"').Replace('/', '\\');

            int portIdx = s.IndexOf(@"\portable\games\", StringComparison.OrdinalIgnoreCase);
            if (portIdx >= 0 || s.StartsWith(@"portable\games\", StringComparison.OrdinalIgnoreCase))
            {
                mode = SwitchSourceMode.PortableGames;
                extracted = (portIdx >= 0 ? s.Substring(portIdx + 16) : s.Substring(15)).Trim('\\', ' ');
                return !string.IsNullOrEmpty(extracted);
            }

            int gamesIdx = s.IndexOf(@"\games\", StringComparison.OrdinalIgnoreCase);
            if (gamesIdx >= 0 || s.StartsWith(@"games\", StringComparison.OrdinalIgnoreCase))
            {
                mode = SwitchSourceMode.RootGames;
                extracted = (gamesIdx >= 0 ? s.Substring(gamesIdx + 7) : s.Substring(6)).Trim('\\', ' ');
                return !string.IsNullOrEmpty(extracted);
            }

            if (File.Exists(s))
            {
                mode = SwitchSourceMode.CustomPath;
                string normRoot = (rootDir ?? "").TrimEnd('\\') + "\\";
                if (!string.IsNullOrEmpty(rootDir) && s.StartsWith(normRoot, StringComparison.OrdinalIgnoreCase))
                {
                    extracted = s.Substring(normRoot.Length);
                }
                else
                {
                    extracted = s;
                }
                return true;
            }

            return false;
        }

        public static string ExtractGameFileInput(string rawInput)
        {
            if (string.IsNullOrWhiteSpace(rawInput)) return "";
            string s = rawInput.Trim().Trim('"').Replace('/', '\\');

            int portIdx = s.IndexOf(@"\portable\games\", StringComparison.OrdinalIgnoreCase);
            if (portIdx >= 0) s = s.Substring(portIdx + 16);
            else if (s.StartsWith(@"portable\games\", StringComparison.OrdinalIgnoreCase)) s = s.Substring(15);

            int gamesIdx = s.IndexOf(@"\games\", StringComparison.OrdinalIgnoreCase);
            if (gamesIdx >= 0) s = s.Substring(gamesIdx + 7);
            else if (s.StartsWith(@"games\", StringComparison.OrdinalIgnoreCase)) s = s.Substring(6);

            return s.Trim('\\', ' ');
        }

        private static string EscapeCSharpString(string value)
        {
            if (value == null) return "";
            return value
                .Replace("\\", "\\\\")
                .Replace("\"", "\\\"")
                .Replace("\r", "")
                .Replace("\n", " ");
        }

        private static string RemoveGamepadUsingBlock(string code)
        {
            Match m = GamepadUsingHeaderRegex.Match(code);
            if (!m.Success) return code;

            int braceStart = code.IndexOf('{', m.Index + m.Length);
            if (braceStart < 0) return code;

            int depth = 0;
            int braceEnd = -1;
            for (int i = braceStart; i < code.Length; i++)
            {
                if (code[i] == '{') depth++;
                else if (code[i] == '}')
                {
                    depth--;
                    if (depth == 0)
                    {
                        braceEnd = i;
                        break;
                    }
                }
            }
            if (braceEnd < 0) return code;

            return code.Substring(0, m.Index) + "Process.Start(startInfo);" + code.Substring(braceEnd + 1);
        }

        public static string BuildPatchedSource(
            string customTemplatePath,
            string relativeGamePath,
            bool optFullscreen,
            bool optHideCursor,
            bool optGamepadQuit,
            string fileDescription,
            string fileVersion,
            string productName,
            string productVersion,
            string copyright,
            string companyName,
            string comments)
        {
            string code = GetTemplateSource(customTemplatePath);

            if (GamePathRegex.IsMatch(code) && !string.IsNullOrWhiteSpace(relativeGamePath))
            {
                string safeVerbatim = relativeGamePath.Replace("\"", "");
                code = GamePathRegex.Replace(code, "${1}@\"" + safeVerbatim + "\"${2}", 1);
            }

            string flags = (optFullscreen ? " --fullscreen" : "") + (optHideCursor ? " --hide-cursor" : "");
            code = ArgsLineRegex.Replace(
                code,
                string.Format("startInfo.Arguments = string.Format(\"\\\"{{0}}\\\"{0}\", gamePath);", flags),
                1);

            if (!optGamepadQuit && GamepadUsingHeaderRegex.IsMatch(code))
            {
                code = RemoveGamepadUsingBlock(code);
            }

            code = Regex.Replace(code, @"^\s*\[assembly:\s*[^\]]+\]\s*\r?\n?", "", RegexOptions.Multiline);

            string normFileVer = VersionResourceHelper.NormalizeFourPartVersion(fileVersion);
            StringBuilder attrs = new StringBuilder();
            attrs.AppendLine("// Auto-generated Windows Assembly Properties");
            attrs.AppendFormat("[assembly: System.Reflection.AssemblyTitle(\"{0}\")]\r\n", EscapeCSharpString(fileDescription));
            attrs.AppendFormat("[assembly: System.Reflection.AssemblyDescription(\"{0}\")]\r\n", EscapeCSharpString(comments));
            attrs.AppendFormat("[assembly: System.Reflection.AssemblyCompany(\"{0}\")]\r\n", EscapeCSharpString(companyName));
            attrs.AppendFormat("[assembly: System.Reflection.AssemblyProduct(\"{0}\")]\r\n", EscapeCSharpString(productName));
            attrs.AppendFormat("[assembly: System.Reflection.AssemblyCopyright(\"{0}\")]\r\n", EscapeCSharpString(copyright));
            attrs.AppendFormat("[assembly: System.Reflection.AssemblyVersion(\"{0}\")]\r\n", normFileVer);
            attrs.AppendFormat("[assembly: System.Reflection.AssemblyFileVersion(\"{0}\")]\r\n", normFileVer);
            attrs.AppendFormat("[assembly: System.Reflection.AssemblyInformationalVersion(\"{0}\")]\r\n", EscapeCSharpString(string.IsNullOrWhiteSpace(productVersion) ? normFileVer : productVersion.Trim()));
            attrs.AppendLine();

            MatchCollection usingMatches = Regex.Matches(code, @"^\s*using\s+(?:[A-Za-z_][A-Za-z0-9_]*\s*=\s*)?[A-Za-z_][A-Za-z0-9_.]*\s*;\s*\r?\n?", RegexOptions.Multiline);
            if (usingMatches.Count > 0)
            {
                Match last = usingMatches[usingMatches.Count - 1];
                int insertPos = last.Index + last.Length;
                code = code.Insert(insertPos, "\r\n" + attrs.ToString());
            }
            else
            {
                code = attrs.ToString() + code;
            }

            return code;
        }
    }

    public class SwitchLauncherCompilerForm : Form
    {
        private readonly string _rootDir;
        private RadioButton rdoPortable;
        private RadioButton rdoGames;
        private RadioButton rdoCustom;
        private Label lblFileLabel;
        private ComboBox cmbGameFile;
        private Label lblPrefix;
        private Button btnBrowseGame;
        private Button btnSyncName;
        private Label lblGamePathPreview;
        private Label lblGameExistsStatus;
        private TextBox txtOutputExe;

        private CheckBox chkFullscreen;
        private CheckBox chkHideCursor;
        private CheckBox chkGamepadQuit;

        private TextBox txtIconSource;
        private PictureBox picIconPreview;
        private Label lblIconInfo;
        private CheckBox chkMultiRes;
        private CheckBox chkSaveIcoSideBySide;

        private TextBox txtFileDesc;
        private TextBox txtFileType;
        private TextBox txtFileVersion;
        private TextBox txtProductName;
        private TextBox txtProductVersion;
        private TextBox txtCopyright;
        private ComboBox cmbLanguage;
        private TextBox txtCompany;
        private TextBox txtComments;

        private Label lblStatus;
        private Button btnResetPreset;
        private Button btnCompile;
        private Button btnOpenFolder;

        private string _lastCompiledExe;
        private bool _isCompiling;
        private bool _suppressModeEvents;
        private SwitchSourceMode _sourceMode = SwitchSourceMode.PortableGames;

        public SwitchLauncherCompilerForm(string rootDir)
        {
            _rootDir = string.IsNullOrWhiteSpace(rootDir) ? AppDomain.CurrentDomain.BaseDirectory : rootDir.TrimEnd('\\');
            InitializeUI();
            LoadDefaultsAndPresets();
            WireDragAndDrop();
        }

        private void InitializeUI()
        {
            this.Text = "Nintendo Switch Launcher Compiler (Windows GUI)";
            this.Font = new Font("Segoe UI", 9F, FontStyle.Regular);
            this.FormBorderStyle = FormBorderStyle.FixedDialog;
            this.MaximizeBox = false;
            this.StartPosition = FormStartPosition.CenterScreen;
            this.BackColor = Color.FromArgb(245, 247, 250);
            this.ClientSize = new Size(824, 718);

            int pad = 14;
            int fullW = this.ClientSize.Width - (pad * 2);

            // Header Banner (Nintendo Switch crimson accent)
            Panel pnlHeader = new Panel();
            pnlHeader.BackColor = Color.FromArgb(30, 32, 44);
            pnlHeader.Dock = DockStyle.Top;
            pnlHeader.Height = 58;

            Panel pnlAccent = new Panel();
            pnlAccent.BackColor = Color.FromArgb(220, 38, 38);
            pnlAccent.Dock = DockStyle.Left;
            pnlAccent.Width = 6;
            pnlHeader.Controls.Add(pnlAccent);

            Label lblTitle = new Label();
            lblTitle.UseMnemonic = false;
            lblTitle.Text = "Ryujinx Nintendo Switch Launcher Compiler";
            lblTitle.Font = new Font("Segoe UI", 12.5F, FontStyle.Bold);
            lblTitle.ForeColor = Color.White;
            lblTitle.AutoSize = true;
            lblTitle.Location = new Point(18, 8);

            Label lblSub = new Label();
            lblSub.UseMnemonic = false;
            lblSub.Text = "Buat Launcher Game Switch (.nsp / .xci / .nro) ke .exe dengan ikon multi-resolusi & properti Windows";
            lblSub.Font = new Font("Segoe UI", 8.5F, FontStyle.Regular);
            lblSub.ForeColor = Color.FromArgb(203, 213, 225);
            lblSub.AutoSize = true;
            lblSub.Location = new Point(19, 34);

            pnlHeader.Controls.Add(lblTitle);
            pnlHeader.Controls.Add(lblSub);
            this.Controls.Add(pnlHeader);

            int y = 70;

            // --- GROUP 1: Target Game, Opsi Ryujinx & Output ---
            GroupBox grpGame = new GroupBox();
            grpGame.Text = " 1. Path Game Switch, Opsi Ryujinx && Output Launcher ";
            grpGame.Font = new Font("Segoe UI", 9F, FontStyle.Bold);
            grpGame.Location = new Point(pad, y);
            grpGame.Size = new Size(fullW, 210);
            this.Controls.Add(grpGame);

            int gy = 24;
            AddLabel(grpGame, "Lokasi Game:", 14, gy + 2, 118);

            rdoPortable = new RadioButton();
            rdoPortable.Text = @"Portable (portable\games\)";
            rdoPortable.Font = new Font("Segoe UI", 8.8F);
            rdoPortable.Checked = true;
            rdoPortable.AutoSize = true;
            rdoPortable.Location = new Point(136, gy + 1);
            rdoPortable.CheckedChanged += delegate { if (rdoPortable.Checked) SwitchMode(SwitchSourceMode.PortableGames); };
            grpGame.Controls.Add(rdoPortable);

            rdoGames = new RadioButton();
            rdoGames.Text = @"Folder Games (games\)";
            rdoGames.Font = new Font("Segoe UI", 8.8F);
            rdoGames.AutoSize = true;
            rdoGames.Location = new Point(322, gy + 1);
            rdoGames.CheckedChanged += delegate { if (rdoGames.Checked) SwitchMode(SwitchSourceMode.RootGames); };
            grpGame.Controls.Add(rdoGames);

            rdoCustom = new RadioButton();
            rdoCustom.Text = "Path Relatif Kustom";
            rdoCustom.Font = new Font("Segoe UI", 8.8F);
            rdoCustom.AutoSize = true;
            rdoCustom.Location = new Point(494, gy + 1);
            rdoCustom.CheckedChanged += delegate { if (rdoCustom.Checked) SwitchMode(SwitchSourceMode.CustomPath); };
            grpGame.Controls.Add(rdoCustom);

            gy += 30;
            lblFileLabel = new Label();
            lblFileLabel.UseMnemonic = false;
            lblFileLabel.Text = "File Game:";
            lblFileLabel.Font = new Font("Segoe UI", 9F, FontStyle.Regular);
            lblFileLabel.Location = new Point(14, gy + 3);
            lblFileLabel.Size = new Size(118, 20);
            grpGame.Controls.Add(lblFileLabel);

            lblPrefix = new Label();
            lblPrefix.UseMnemonic = false;
            lblPrefix.Text = @"portable\games\";
            lblPrefix.Font = new Font("Consolas", 9F, FontStyle.Bold);
            lblPrefix.ForeColor = Color.FromArgb(55, 65, 81);
            lblPrefix.AutoSize = true;
            lblPrefix.Location = new Point(136, gy + 4);
            grpGame.Controls.Add(lblPrefix);

            cmbGameFile = new ComboBox();
            cmbGameFile.Font = new Font("Segoe UI", 9F);
            cmbGameFile.Location = new Point(252, gy);
            cmbGameFile.Size = new Size(442, 24);
            cmbGameFile.TextChanged += delegate { UpdateGamePreview(); };
            grpGame.Controls.Add(cmbGameFile);

            btnBrowseGame = CreateFlatButton("Browse...", 700, gy - 1, 82, 26);
            btnBrowseGame.Click += delegate { BrowseGameFile(); };
            grpGame.Controls.Add(btnBrowseGame);

            gy += 27;
            lblGamePathPreview = new Label();
            lblGamePathPreview.UseMnemonic = false;
            lblGamePathPreview.Font = new Font("Consolas", 8.2F, FontStyle.Regular);
            lblGamePathPreview.ForeColor = Color.FromArgb(30, 64, 175);
            lblGamePathPreview.Location = new Point(136, gy);
            lblGamePathPreview.Size = new Size(646, 18);
            grpGame.Controls.Add(lblGamePathPreview);

            gy += 18;
            lblGameExistsStatus = new Label();
            lblGameExistsStatus.UseMnemonic = false;
            lblGameExistsStatus.Font = new Font("Segoe UI", 8F, FontStyle.Italic);
            lblGameExistsStatus.Location = new Point(136, gy);
            lblGameExistsStatus.Size = new Size(646, 18);
            grpGame.Controls.Add(lblGameExistsStatus);

            gy += 24;
            AddLabel(grpGame, "Output Launcher:", 14, gy + 3, 118);
            txtOutputExe = new TextBox();
            txtOutputExe.Font = new Font("Segoe UI", 9F);
            txtOutputExe.Location = new Point(136, gy);
            txtOutputExe.Size = new Size(450, 24);
            grpGame.Controls.Add(txtOutputExe);

            btnSyncName = CreateFlatButton("= Nama Game", 592, gy - 1, 102, 26);
            btnSyncName.Font = new Font("Segoe UI", 8.2F);
            btnSyncName.Click += delegate { SyncOutputNameFromGame(); };
            grpGame.Controls.Add(btnSyncName);

            Button btnBrowseOut = CreateFlatButton("Browse...", 700, gy - 1, 82, 26);
            btnBrowseOut.Click += delegate { BrowseOutputExe(); };
            grpGame.Controls.Add(btnBrowseOut);

            gy += 34;
            AddLabel(grpGame, "Opsi Ryujinx:", 14, gy + 2, 118);
            chkFullscreen = new CheckBox();
            chkFullscreen.Text = "Fullscreen (--fullscreen)";
            chkFullscreen.Font = new Font("Segoe UI", 8.8F);
            chkFullscreen.Checked = true;
            chkFullscreen.AutoSize = true;
            chkFullscreen.Location = new Point(136, gy + 1);
            grpGame.Controls.Add(chkFullscreen);

            chkHideCursor = new CheckBox();
            chkHideCursor.Text = "Sembunyikan Kursor (--hide-cursor)";
            chkHideCursor.Font = new Font("Segoe UI", 8.8F);
            chkHideCursor.Checked = false;
            chkHideCursor.AutoSize = true;
            chkHideCursor.Location = new Point(310, gy + 1);
            grpGame.Controls.Add(chkHideCursor);

            chkGamepadQuit = new CheckBox();
            chkGamepadQuit.Text = "Keluar via Stik (Select + Start)";
            chkGamepadQuit.Font = new Font("Segoe UI", 8.8F);
            chkGamepadQuit.Checked = true;
            chkGamepadQuit.AutoSize = true;
            chkGamepadQuit.Location = new Point(556, gy + 1);
            grpGame.Controls.Add(chkGamepadQuit);

            y += grpGame.Height + 10;

            // --- GROUP 2: Icon Launcher Multi-Resolusi ---
            GroupBox grpIcon = new GroupBox();
            grpIcon.Text = " 2. Icon Launcher Multi-Resolusi (Hybrid BMP+PNG) ";
            grpIcon.Font = new Font("Segoe UI", 9F, FontStyle.Bold);
            grpIcon.Location = new Point(pad, y);
            grpIcon.Size = new Size(fullW, 122);
            this.Controls.Add(grpIcon);

            Panel pnlPreviewFrame = new Panel();
            pnlPreviewFrame.BackColor = Color.White;
            pnlPreviewFrame.BorderStyle = BorderStyle.FixedSingle;
            pnlPreviewFrame.Location = new Point(14, 24);
            pnlPreviewFrame.Size = new Size(84, 84);
            grpIcon.Controls.Add(pnlPreviewFrame);

            picIconPreview = new PictureBox();
            picIconPreview.Dock = DockStyle.Fill;
            picIconPreview.SizeMode = PictureBoxSizeMode.Zoom;
            pnlPreviewFrame.Controls.Add(picIconPreview);

            AddLabel(grpIcon, "File Gambar / Ikon:", 112, 27, 118);
            txtIconSource = new TextBox();
            txtIconSource.Font = new Font("Segoe UI", 9F);
            txtIconSource.Location = new Point(236, 24);
            txtIconSource.Size = new Size(376, 24);
            txtIconSource.TextChanged += delegate { UpdateIconPreview(); };
            grpIcon.Controls.Add(txtIconSource);

            Button btnResetIcon = CreateFlatButton("icon.png", 618, 23, 76, 26);
            btnResetIcon.Font = new Font("Segoe UI", 8.2F);
            btnResetIcon.Click += delegate { ResetToRootIconPng(); };
            grpIcon.Controls.Add(btnResetIcon);

            Button btnBrowseIcon = CreateFlatButton("Browse...", 700, 23, 82, 26);
            btnBrowseIcon.Click += delegate { BrowseIconSource(); };
            grpIcon.Controls.Add(btnBrowseIcon);

            chkMultiRes = new CheckBox();
            chkMultiRes.Text = "Konversi otomatis ke ICO multi-resolusi (16-48 px DIB + 64-256 px PNG)";
            chkMultiRes.Font = new Font("Segoe UI", 8.8F);
            chkMultiRes.Checked = true;
            chkMultiRes.AutoSize = true;
            chkMultiRes.Location = new Point(112, 54);
            grpIcon.Controls.Add(chkMultiRes);

            chkSaveIcoSideBySide = new CheckBox();
            chkSaveIcoSideBySide.Text = "Simpan juga file .ico hasil konversi di folder output";
            chkSaveIcoSideBySide.Font = new Font("Segoe UI", 8.5F);
            chkSaveIcoSideBySide.Checked = false;
            chkSaveIcoSideBySide.AutoSize = true;
            chkSaveIcoSideBySide.Location = new Point(112, 76);
            grpIcon.Controls.Add(chkSaveIcoSideBySide);

            lblIconInfo = new Label();
            lblIconInfo.UseMnemonic = false;
            lblIconInfo.Font = new Font("Segoe UI", 8F, FontStyle.Italic);
            lblIconInfo.ForeColor = Color.FromArgb(75, 85, 99);
            lblIconInfo.Location = new Point(112, 98);
            lblIconInfo.Size = new Size(670, 18);
            grpIcon.Controls.Add(lblIconInfo);

            y += grpIcon.Height + 10;

            // --- GROUP 3: Rincian Properti Program Windows ---
            GroupBox grpProps = new GroupBox();
            grpProps.Text = " 3. Rincian Properti Program Windows (Tab Details) ";
            grpProps.Font = new Font("Segoe UI", 9F, FontStyle.Bold);
            grpProps.Location = new Point(pad, y);
            grpProps.Size = new Size(fullW, 206);
            this.Controls.Add(grpProps);

            int py = 25;
            int col1LblX = 14, col1TxtX = 136, col1W = 246;
            int col2LblX = 402, col2TxtX = 530, col2W = 252;

            AddLabel(grpProps, "Keterangan File:", col1LblX, py + 3, 118);
            txtFileDesc = AddTextBox(grpProps, col1TxtX, py, col1W);

            AddLabel(grpProps, "Jenis (Otomatis):", col2LblX, py + 3, 124);
            txtFileType = AddTextBox(grpProps, col2TxtX, py, col2W);
            txtFileType.Text = "Aplikasi (.exe) [VFT_APP]";
            txtFileType.ReadOnly = true;
            txtFileType.BackColor = Color.FromArgb(236, 239, 244);

            py += 33;
            AddLabel(grpProps, "Versi File:", col1LblX, py + 3, 118);
            txtFileVersion = AddTextBox(grpProps, col1TxtX, py, col1W);

            AddLabel(grpProps, "Product Version:", col2LblX, py + 3, 124);
            txtProductVersion = AddTextBox(grpProps, col2TxtX, py, col2W);

            py += 33;
            AddLabel(grpProps, "Product Name:", col1LblX, py + 3, 118);
            txtProductName = AddTextBox(grpProps, col1TxtX, py, col1W);

            AddLabel(grpProps, "Bahasa (Language):", col2LblX, py + 3, 124);
            cmbLanguage = new ComboBox();
            cmbLanguage.Font = new Font("Segoe UI", 9F);
            cmbLanguage.DropDownStyle = ComboBoxStyle.DropDownList;
            cmbLanguage.Location = new Point(col2TxtX, py);
            cmbLanguage.Size = new Size(col2W, 24);
            cmbLanguage.Items.Add(new LangItem("Indonesia (0x0421)", 0x0421));
            cmbLanguage.Items.Add(new LangItem("English - United States (0x0409)", 0x0409));
            cmbLanguage.Items.Add(new LangItem("Bahasa Netral (0x0000)", 0x0000));
            cmbLanguage.Items.Add(new LangItem("English - United Kingdom (0x0809)", 0x0809));
            cmbLanguage.Items.Add(new LangItem("Japanese - Japan (0x0411)", 0x0411));
            cmbLanguage.Items.Add(new LangItem("Chinese - Simplified (0x0804)", 0x0804));
            cmbLanguage.Items.Add(new LangItem("Korean - Korea (0x0412)", 0x0412));
            cmbLanguage.SelectedIndex = 0;
            grpProps.Controls.Add(cmbLanguage);

            py += 33;
            AddLabel(grpProps, "Hak Cipta:", col1LblX, py + 3, 118);
            txtCopyright = AddTextBox(grpProps, col1TxtX, py, col1W);

            AddLabel(grpProps, "Perusahaan (Ops.):", col2LblX, py + 3, 124);
            txtCompany = AddTextBox(grpProps, col2TxtX, py, col2W);

            py += 33;
            AddLabel(grpProps, "Komentar (Ops.):", col1LblX, py + 3, 118);
            txtComments = AddTextBox(grpProps, col1TxtX, py, 646);

            y += grpProps.Height + 12;

            // --- Bottom Bar: Status & Action Buttons ---
            lblStatus = new Label();
            lblStatus.UseMnemonic = false;
            lblStatus.Text = "Siap (drag & drop file .nsp/.xci/.nro atau gambar ikon ke jendela ini).";
            lblStatus.Font = new Font("Segoe UI", 8.8F, FontStyle.Regular);
            lblStatus.ForeColor = Color.FromArgb(55, 65, 81);
            lblStatus.Location = new Point(pad, y + 8);
            lblStatus.Size = new Size(360, 24);
            this.Controls.Add(lblStatus);

            btnResetPreset = CreateFlatButton("Reset Preset", 380, y, 96, 34);
            btnResetPreset.Click += delegate { ResetToFactoryDefaults(); };
            this.Controls.Add(btnResetPreset);

            btnOpenFolder = CreateFlatButton("Buka Lokasi EXE", 484, y, 124, 34);
            btnOpenFolder.Enabled = false;
            btnOpenFolder.Click += delegate { OpenOutputLocation(); };
            this.Controls.Add(btnOpenFolder);

            btnCompile = new Button();
            btnCompile.Text = "Kompilasi Launcher (.exe)";
            btnCompile.Font = new Font("Segoe UI", 9.5F, FontStyle.Bold);
            btnCompile.BackColor = Color.FromArgb(220, 38, 38);
            btnCompile.ForeColor = Color.White;
            btnCompile.FlatStyle = FlatStyle.Flat;
            btnCompile.FlatAppearance.BorderSize = 0;
            btnCompile.Cursor = Cursors.Hand;
            btnCompile.Location = new Point(616, y);
            btnCompile.Size = new Size(194, 34);
            btnCompile.Click += delegate { StartCompileAsync(); };
            this.Controls.Add(btnCompile);

            this.FormClosing += delegate { SaveCurrentPresets(); };
        }

        private void AddLabel(Control parent, string text, int x, int y, int width)
        {
            Label lbl = new Label();
            lbl.UseMnemonic = false;
            lbl.Text = text;
            lbl.Font = new Font("Segoe UI", 9F, FontStyle.Regular);
            lbl.Location = new Point(x, y);
            lbl.Size = new Size(width, 20);
            parent.Controls.Add(lbl);
        }

        private TextBox AddTextBox(Control parent, int x, int y, int width)
        {
            TextBox tb = new TextBox();
            tb.Font = new Font("Segoe UI", 9F);
            tb.Location = new Point(x, y);
            tb.Size = new Size(width, 24);
            parent.Controls.Add(tb);
            return tb;
        }

        private Button CreateFlatButton(string text, int x, int y, int w, int h)
        {
            Button btn = new Button();
            btn.Text = text;
            btn.Font = new Font("Segoe UI", 8.5F, FontStyle.Regular);
            btn.BackColor = Color.White;
            btn.FlatStyle = FlatStyle.Flat;
            btn.FlatAppearance.BorderColor = Color.FromArgb(203, 213, 225);
            btn.Cursor = Cursors.Hand;
            btn.Location = new Point(x, y);
            btn.Size = new Size(w, h);
            return btn;
        }

        private void WireDragAndDrop()
        {
            this.AllowDrop = true;
            this.DragEnter += (s, e) =>
            {
                if (e.Data.GetDataPresent(DataFormats.FileDrop))
                {
                    e.Effect = DragDropEffects.Copy;
                }
            };
            this.DragDrop += (s, e) =>
            {
                string[] files = e.Data.GetData(DataFormats.FileDrop) as string[];
                if (files == null || files.Length == 0) return;
                string dropped = files[0];

                if (File.Exists(dropped))
                {
                    string ext = (Path.GetExtension(dropped) ?? "").ToLowerInvariant();
                    string fn = Path.GetFileName(dropped);
                    if (ext == ".png" || ext == ".ico" || ext == ".jpg" || ext == ".jpeg" || ext == ".bmp")
                    {
                        txtIconSource.Text = dropped;
                        lblStatus.Text = "Gambar ikon dimuat: " + fn;
                        lblStatus.ForeColor = Color.FromArgb(37, 99, 235);
                    }
                    else if (SwitchCompilerCore.IsSwitchGameFile(dropped))
                    {
                        SwitchSourceMode detectedMode;
                        string extracted;
                        if (SwitchCompilerCore.TryDetectModeFromPath(dropped, _rootDir, out detectedMode, out extracted))
                        {
                            SetModeAndInput(detectedMode, extracted);
                            lblStatus.Text = "Game Switch dimuat: " + fn;
                            lblStatus.ForeColor = Color.FromArgb(37, 99, 235);
                        }
                    }
                }
            };
        }

        private void LoadDefaultsAndPresets()
        {
            txtOutputExe.Text = "MyAppLauncher.exe";
            ResetToRootIconPng();

            try
            {
                string rootPng = Path.Combine(_rootDir, "icon.png");
                if (File.Exists(rootPng))
                {
                    using (Bitmap bmp = new Bitmap(rootPng))
                    {
                        IntPtr hIcon = bmp.GetHicon();
                        this.Icon = (Icon)Icon.FromHandle(hIcon).Clone();
                        NativeMethods.DestroyIcon(hIcon);
                    }
                }
            }
            catch { }

            ApplyDefaultPropertyFields();
            ApplySavedPresets();
            UpdateSourceModeUI(true);
            UpdateGamePreview();
        }

        private void ApplyDefaultPropertyFields()
        {
            txtFileDesc.Text = "MyApp Switch Launcher";
            txtFileVersion.Text = "1.0.0.0";
            txtProductVersion.Text = "1.0.0.0";
            txtProductName.Text = "Nintendo Switch Ryujinx Launcher";
            txtCopyright.Text = "Copyright \u00A9 2026";
            txtCompany.Text = "Custom Switch Launcher";
            txtComments.Text = "Standalone Nintendo Switch Game Launcher for Ryujinx";
            cmbLanguage.SelectedIndex = 0;
            chkMultiRes.Checked = true;
            chkSaveIcoSideBySide.Checked = false;
            chkFullscreen.Checked = true;
            chkHideCursor.Checked = false;
            chkGamepadQuit.Checked = true;
        }

        private void ApplySavedPresets()
        {
            var cfg = PresetConfig.Load();
            if (cfg.Count == 0) return;

            string val;
            if (cfg.TryGetValue("FileDesc", out val) && !string.IsNullOrWhiteSpace(val)) txtFileDesc.Text = val;
            if (cfg.TryGetValue("FileVersion", out val) && !string.IsNullOrWhiteSpace(val)) txtFileVersion.Text = val;
            if (cfg.TryGetValue("ProductVersion", out val) && !string.IsNullOrWhiteSpace(val)) txtProductVersion.Text = val;
            if (cfg.TryGetValue("ProductName", out val) && !string.IsNullOrWhiteSpace(val)) txtProductName.Text = val;
            if (cfg.TryGetValue("Copyright", out val)) txtCopyright.Text = val;
            if (cfg.TryGetValue("Company", out val)) txtCompany.Text = val;
            if (cfg.TryGetValue("Comments", out val)) txtComments.Text = val;

            ushort savedLang;
            if (cfg.TryGetValue("LanguageId", out val) && ushort.TryParse(val, out savedLang))
            {
                for (int i = 0; i < cmbLanguage.Items.Count; i++)
                {
                    LangItem li = cmbLanguage.Items[i] as LangItem;
                    if (li != null && li.LangId == savedLang)
                    {
                        cmbLanguage.SelectedIndex = i;
                        break;
                    }
                }
            }

            bool b;
            if (cfg.TryGetValue("MultiRes", out val) && bool.TryParse(val, out b)) chkMultiRes.Checked = b;
            if (cfg.TryGetValue("SaveIcoSideBySide", out val) && bool.TryParse(val, out b)) chkSaveIcoSideBySide.Checked = b;
            if (cfg.TryGetValue("OptFullscreen", out val) && bool.TryParse(val, out b)) chkFullscreen.Checked = b;
            if (cfg.TryGetValue("OptHideCursor", out val) && bool.TryParse(val, out b)) chkHideCursor.Checked = b;
            if (cfg.TryGetValue("OptGamepadQuit", out val) && bool.TryParse(val, out b)) chkGamepadQuit.Checked = b;

            SwitchSourceMode savedMode;
            if (cfg.TryGetValue("SwitchSourceMode", out val) && Enum.TryParse(val, true, out savedMode))
            {
                _suppressModeEvents = true;
                _sourceMode = savedMode;
                rdoPortable.Checked = (savedMode == SwitchSourceMode.PortableGames);
                rdoGames.Checked = (savedMode == SwitchSourceMode.RootGames);
                rdoCustom.Checked = (savedMode == SwitchSourceMode.CustomPath);
                _suppressModeEvents = false;
            }
        }

        private void SaveCurrentPresets()
        {
            LangItem li = cmbLanguage.SelectedItem as LangItem;
            var dict = new Dictionary<string, string>
            {
                { "SwitchSourceMode", _sourceMode.ToString() },
                { "FileDesc", txtFileDesc.Text.Trim() },
                { "FileVersion", txtFileVersion.Text.Trim() },
                { "ProductVersion", txtProductVersion.Text.Trim() },
                { "ProductName", txtProductName.Text.Trim() },
                { "Copyright", txtCopyright.Text.Trim() },
                { "Company", txtCompany.Text.Trim() },
                { "Comments", txtComments.Text.Trim() },
                { "LanguageId", (li != null ? li.LangId : (ushort)0x0421).ToString() },
                { "MultiRes", chkMultiRes.Checked.ToString() },
                { "SaveIcoSideBySide", chkSaveIcoSideBySide.Checked.ToString() },
                { "OptFullscreen", chkFullscreen.Checked.ToString() },
                { "OptHideCursor", chkHideCursor.Checked.ToString() },
                { "OptGamepadQuit", chkGamepadQuit.Checked.ToString() }
            };
            PresetConfig.Save(dict);
        }

        private void ResetToFactoryDefaults()
        {
            ApplyDefaultPropertyFields();
            ResetToRootIconPng();
            SaveCurrentPresets();
            lblStatus.Text = "Preset dikembalikan ke pengaturan awal.";
            lblStatus.ForeColor = Color.FromArgb(37, 99, 235);
        }

        private void SetModeAndInput(SwitchSourceMode mode, string inputValue)
        {
            _suppressModeEvents = true;
            _sourceMode = mode;
            rdoPortable.Checked = (mode == SwitchSourceMode.PortableGames);
            rdoGames.Checked = (mode == SwitchSourceMode.RootGames);
            rdoCustom.Checked = (mode == SwitchSourceMode.CustomPath);
            _suppressModeEvents = false;

            UpdateSourceModeUI(false);
            cmbGameFile.Text = inputValue ?? "";
            UpdateGamePreview();
        }

        private void SwitchMode(SwitchSourceMode mode)
        {
            if (_suppressModeEvents) return;
            _sourceMode = mode;
            UpdateSourceModeUI(true);
            UpdateGamePreview();
        }

        private void PopulateGameDropdown(string subDirRel)
        {
            string targetDir = Path.Combine(_rootDir, subDirRel);
            if (!Directory.Exists(targetDir)) return;
            foreach (string file in Directory.GetFiles(targetDir))
            {
                if (SwitchCompilerCore.IsSwitchGameFile(file))
                {
                    cmbGameFile.Items.Add(Path.GetFileName(file));
                }
            }
        }

        private void UpdateSourceModeUI(bool populateDefaultValue)
        {
            int rowY = lblFileLabel.Location.Y - 3;
            cmbGameFile.Items.Clear();

            if (_sourceMode == SwitchSourceMode.PortableGames)
            {
                lblFileLabel.Text = "File Game:";
                lblPrefix.Text = @"portable\games\";
                lblPrefix.Visible = true;
                cmbGameFile.Location = new Point(252, rowY);
                cmbGameFile.Size = new Size(442, 24);

                PopulateGameDropdown(@"portable\games");
                if (populateDefaultValue)
                {
                    cmbGameFile.Text = cmbGameFile.Items.Count > 0 ? cmbGameFile.Items[0].ToString() : "MyContent.nsp";
                }
            }
            else if (_sourceMode == SwitchSourceMode.RootGames)
            {
                lblFileLabel.Text = "File Game:";
                lblPrefix.Text = @"games\";
                lblPrefix.Visible = true;
                cmbGameFile.Location = new Point(190, rowY);
                cmbGameFile.Size = new Size(504, 24);

                PopulateGameDropdown("games");
                if (populateDefaultValue)
                {
                    cmbGameFile.Text = cmbGameFile.Items.Count > 0 ? cmbGameFile.Items[0].ToString() : "Game.nsp";
                }
            }
            else
            {
                lblFileLabel.Text = "Path Relatif:";
                lblPrefix.Visible = false;
                cmbGameFile.Location = new Point(136, rowY);
                cmbGameFile.Size = new Size(558, 24);

                if (populateDefaultValue)
                {
                    cmbGameFile.Text = @"portable\games\MyContent.nsp";
                }
            }
        }

        private string GetEffectiveGameInput()
        {
            string raw = (cmbGameFile.Text ?? "").Trim().Trim('"');
            if (_sourceMode == SwitchSourceMode.PortableGames || _sourceMode == SwitchSourceMode.RootGames)
            {
                return SwitchCompilerCore.ExtractGameFileInput(raw);
            }
            return raw.Replace('/', '\\').TrimStart('\\');
        }

        private string GetEffectiveRelativeGamePath()
        {
            return SwitchCompilerCore.BuildRelativeGamePath(_sourceMode, GetEffectiveGameInput());
        }

        private void ResetToRootIconPng()
        {
            string rootPng = Path.Combine(_rootDir, "icon.png");
            if (File.Exists(rootPng))
            {
                txtIconSource.Text = rootPng;
            }
            else
            {
                string fallbackIco = Path.Combine(_rootDir, "game.ico");
                txtIconSource.Text = File.Exists(fallbackIco) ? fallbackIco : "";
            }
            UpdateIconPreview();
        }

        private void UpdateGamePreview()
        {
            string input = GetEffectiveGameInput();
            if (string.IsNullOrEmpty(input))
            {
                lblGamePathPreview.Text = _sourceMode == SwitchSourceMode.PortableGames
                    ? @"Path di Launcher: portable\games\[NAMA_FILE.nsp]"
                    : (_sourceMode == SwitchSourceMode.RootGames ? @"Path di Launcher: games\[NAMA_FILE.nsp]" : "Path di Launcher: [PATH_RELATIF_GAME]");
                lblGameExistsStatus.Text = "Masukkan nama file game Switch (.nsp / .xci / .nro).";
                lblGameExistsStatus.ForeColor = Color.FromArgb(180, 83, 9);
                return;
            }

            string relPath = GetEffectiveRelativeGamePath();
            lblGamePathPreview.Text = "Path di Launcher: " + relPath;

            string fullPath = Path.IsPathRooted(relPath) ? relPath : Path.Combine(_rootDir, relPath);
            if (File.Exists(fullPath))
            {
                lblGameExistsStatus.Text = "[OK] File game ditemukan di folder root.";
                lblGameExistsStatus.ForeColor = Color.FromArgb(21, 128, 61);
            }
            else
            {
                lblGameExistsStatus.Text = "[INFO] File game belum ada di folder ini (kompilasi tetap dapat dilanjutkan).";
                lblGameExistsStatus.ForeColor = Color.FromArgb(100, 116, 139);
            }
        }

        private void SyncOutputNameFromGame()
        {
            string input = GetEffectiveGameInput();
            if (!string.IsNullOrEmpty(input))
            {
                string baseName = Path.GetFileNameWithoutExtension(input);
                string cleanName = SwitchCompilerCore.SanitizeFileName(baseName);
                if (!string.IsNullOrEmpty(cleanName))
                {
                    txtOutputExe.Text = cleanName + ".exe";
                    txtFileDesc.Text = cleanName + " Launcher";
                }
            }
        }

        private void UpdateIconPreview()
        {
            if (picIconPreview.Image != null)
            {
                Image old = picIconPreview.Image;
                picIconPreview.Image = null;
                old.Dispose();
            }

            string path = (txtIconSource.Text ?? "").Trim().Trim('"');
            if (string.IsNullOrEmpty(path))
            {
                lblIconInfo.Text = "Tidak ada ikon dipilih (EXE akan dikompilasi tanpa ikon kustom).";
                lblIconInfo.ForeColor = Color.FromArgb(180, 83, 9);
                return;
            }

            if (!Path.IsPathRooted(path)) path = Path.Combine(_rootDir, path);
            if (!File.Exists(path))
            {
                lblIconInfo.Text = "File ikon tidak ditemukan: " + Path.GetFileName(path);
                lblIconInfo.ForeColor = Color.FromArgb(185, 28, 28);
                return;
            }

            try
            {
                Image preview = IconHelper.LoadSourceImage(path);
                picIconPreview.Image = preview;
                lblIconInfo.Text = string.Format("Sumber: {0} ({1} x {2} px) - Fit proporsional tanpa crop.", Path.GetFileName(path), preview.Width, preview.Height);
                lblIconInfo.ForeColor = Color.FromArgb(21, 128, 61);
            }
            catch (Exception ex)
            {
                lblIconInfo.Text = "Gagal memuat pratinjau gambar: " + ex.Message;
                lblIconInfo.ForeColor = Color.FromArgb(185, 28, 28);
            }
        }

        private void BrowseGameFile()
        {
            using (OpenFileDialog dlg = new OpenFileDialog())
            {
                dlg.Title = "Pilih File Game Nintendo Switch (.nsp / .xci / .nro)";
                dlg.Filter = "Switch Game Files (*.nsp;*.xci;*.nro;*.nca;*.nso)|*.nsp;*.xci;*.nro;*.nca;*.nso|All Files (*.*)|*.*";
                string portGames = Path.Combine(_rootDir, @"portable\games");
                string rootGames = Path.Combine(_rootDir, "games");
                dlg.InitialDirectory = Directory.Exists(portGames) ? portGames : (Directory.Exists(rootGames) ? rootGames : _rootDir);
                if (dlg.ShowDialog(this) == DialogResult.OK)
                {
                    SwitchSourceMode detectedMode;
                    string extracted;
                    if (SwitchCompilerCore.TryDetectModeFromPath(dlg.FileName, _rootDir, out detectedMode, out extracted))
                    {
                        SetModeAndInput(detectedMode, extracted);
                    }
                    else
                    {
                        cmbGameFile.Text = Path.GetFileName(dlg.FileName);
                    }
                }
            }
        }

        private void BrowseOutputExe()
        {
            using (SaveFileDialog dlg = new SaveFileDialog())
            {
                dlg.Title = "Simpan Output Launcher (.exe)";
                dlg.Filter = "Windows Executable (*.exe)|*.exe";
                dlg.InitialDirectory = _rootDir;
                dlg.FileName = string.IsNullOrWhiteSpace(txtOutputExe.Text) ? "Launcher.exe" : Path.GetFileName(txtOutputExe.Text.Trim());
                if (dlg.ShowDialog(this) == DialogResult.OK)
                {
                    txtOutputExe.Text = dlg.FileName;
                }
            }
        }

        private void BrowseIconSource()
        {
            using (OpenFileDialog dlg = new OpenFileDialog())
            {
                dlg.Title = "Pilih Gambar atau File Ikon Launcher";
                dlg.Filter = "Semua Gambar & Ikon (*.png;*.ico;*.jpg;*.jpeg;*.bmp)|*.png;*.ico;*.jpg;*.jpeg;*.bmp|PNG Image (*.png)|*.png|Windows Icon (*.ico)|*.ico|All Files (*.*)|*.*";
                dlg.InitialDirectory = _rootDir;
                if (dlg.ShowDialog(this) == DialogResult.OK)
                {
                    txtIconSource.Text = dlg.FileName;
                }
            }
        }

        private void OpenOutputLocation()
        {
            if (!string.IsNullOrEmpty(_lastCompiledExe) && File.Exists(_lastCompiledExe))
            {
                Process.Start("explorer.exe", "/select,\"" + _lastCompiledExe + "\"");
            }
        }

        private void StartCompileAsync()
        {
            if (_isCompiling) return;

            string cscPath = SwitchCompilerCore.FindCscPath();
            if (string.IsNullOrEmpty(cscPath))
            {
                MessageBox.Show(this, "Compiler csc.exe (.NET Framework v4.0.30319) tidak ditemukan di Windows.", "Compiler Error", MessageBoxButtons.OK, MessageBoxIcon.Error);
                return;
            }

            SwitchSourceMode activeMode = _sourceMode;
            string gameInput = GetEffectiveGameInput();
            string relativeGamePath = GetEffectiveRelativeGamePath();
            string gameErr = SwitchCompilerCore.ValidateGameInput(activeMode, gameInput);
            if (gameErr != null)
            {
                MessageBox.Show(this, gameErr, "Validasi Input", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                cmbGameFile.Focus();
                return;
            }
            cmbGameFile.Text = gameInput;

            string outErr = SwitchCompilerCore.ValidateOutputFileName(txtOutputExe.Text);
            if (outErr != null)
            {
                MessageBox.Show(this, outErr, "Validasi Input", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                txtOutputExe.Focus();
                return;
            }

            string outInput = txtOutputExe.Text.Trim().Trim('"');
            if (!outInput.EndsWith(".exe", StringComparison.OrdinalIgnoreCase))
            {
                outInput += ".exe";
                txtOutputExe.Text = outInput;
            }
            string outputExe = Path.IsPathRooted(outInput) ? outInput : Path.Combine(_rootDir, outInput);

            string iconInput = (txtIconSource.Text ?? "").Trim().Trim('"');
            if (!string.IsNullOrEmpty(iconInput) && !Path.IsPathRooted(iconInput))
            {
                iconInput = Path.Combine(_rootDir, iconInput);
            }
            if (!string.IsNullOrEmpty(iconInput) && !File.Exists(iconInput))
            {
                MessageBox.Show(this, "File gambar/ikon tidak ditemukan:\n" + iconInput, "File Ikon Tidak Ditemukan", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                return;
            }

            SaveCurrentPresets();

            string customTemplate = Path.Combine(_rootDir, "SwitchLauncher.cs");
            LangItem selectedLang = cmbLanguage.SelectedItem as LangItem;
            ushort langId = selectedLang != null ? selectedLang.LangId : (ushort)0x0421;
            string langDisplay = selectedLang != null ? selectedLang.Display : "Default";
            bool multiRes = chkMultiRes.Checked;
            bool saveIcoSideBySide = chkSaveIcoSideBySide.Checked;
            bool optFullscreen = chkFullscreen.Checked;
            bool optHideCursor = chkHideCursor.Checked;
            bool optGamepadQuit = chkGamepadQuit.Checked;

            string fileDesc = txtFileDesc.Text.Trim();
            string fileVer = string.IsNullOrWhiteSpace(txtFileVersion.Text) ? "1.0.0.0" : txtFileVersion.Text.Trim();
            string prodVer = string.IsNullOrWhiteSpace(txtProductVersion.Text) ? fileVer : txtProductVersion.Text.Trim();
            string prodName = txtProductName.Text.Trim();
            string copyright = txtCopyright.Text.Trim();
            string company = txtCompany.Text.Trim();
            string comments = txtComments.Text.Trim();
            string originalFileName = Path.GetFileName(outputExe);

            _isCompiling = true;
            btnCompile.Enabled = false;
            btnResetPreset.Enabled = false;
            lblStatus.Text = "Sedang mengompilasi launcher Switch di latar belakang...";
            lblStatus.ForeColor = Color.FromArgb(37, 99, 235);

            Thread worker = new Thread(() =>
            {
                string tempDir = Path.Combine(Path.GetTempPath(), "SwitchLauncherBuild_" + Guid.NewGuid().ToString("N"));
                try
                {
                    string outputDir = Path.GetDirectoryName(outputExe);
                    if (!Directory.Exists(outputDir)) Directory.CreateDirectory(outputDir);
                    Directory.CreateDirectory(tempDir);

                    string icoToUse = null;
                    if (!string.IsNullOrEmpty(iconInput))
                    {
                        string ext = (Path.GetExtension(iconInput) ?? "").ToLowerInvariant();
                        if (multiRes || ext != ".ico")
                        {
                            icoToUse = Path.Combine(tempDir, "switch_multi.ico");
                            IconHelper.ConvertImageToMultiResIco(iconInput, icoToUse);

                            if (saveIcoSideBySide)
                            {
                                string savedIco = Path.ChangeExtension(outputExe, ".ico");
                                File.Copy(icoToUse, savedIco, true);
                            }
                        }
                        else
                        {
                            icoToUse = iconInput;
                        }
                    }

                    string patchedCode = SwitchCompilerCore.BuildPatchedSource(
                        customTemplate, relativeGamePath, optFullscreen, optHideCursor, optGamepadQuit,
                        fileDesc, fileVer, prodName, prodVer, copyright, company, comments);
                    string tempCs = Path.Combine(tempDir, "SwitchLauncher_TempBuild.cs");
                    File.WriteAllText(tempCs, patchedCode, Encoding.UTF8);

                    StringBuilder args = new StringBuilder();
                    args.Append("/nologo /target:winexe /optimize+ ");
                    if (!string.IsNullOrEmpty(icoToUse))
                    {
                        args.AppendFormat("/win32icon:\"{0}\" ", icoToUse);
                    }
                    args.AppendFormat("/out:\"{0}\" ", outputExe);
                    args.Append("/reference:System.Windows.Forms.dll ");
                    args.AppendFormat("\"{0}\"", tempCs);

                    ProcessStartInfo psi = new ProcessStartInfo();
                    psi.FileName = cscPath;
                    psi.Arguments = args.ToString();
                    psi.UseShellExecute = false;
                    psi.RedirectStandardOutput = true;
                    psi.RedirectStandardError = true;
                    psi.CreateNoWindow = true;

                    string stdOut, stdErr;
                    int exitCode;
                    using (Process p = Process.Start(psi))
                    {
                        stdOut = p.StandardOutput.ReadToEnd();
                        stdErr = p.StandardError.ReadToEnd();
                        p.WaitForExit();
                        exitCode = p.ExitCode;
                    }

                    if (exitCode != 0)
                    {
                        string errMsg = (stdOut + "\n" + stdErr).Trim();
                        this.BeginInvoke((Action)(() =>
                        {
                            lblStatus.Text = "Kompilasi gagal!";
                            lblStatus.ForeColor = Color.FromArgb(185, 28, 28);
                            MessageBox.Show(this, "Terjadi kesalahan saat kompilasi csc.exe:\n\n" + errMsg, "Kompilasi Gagal", MessageBoxButtons.OK, MessageBoxIcon.Error);
                        }));
                        return;
                    }

                    VersionResourceHelper.UpdateExeVersionInfo(
                        outputExe,
                        langId,
                        fileDesc,
                        VersionResourceHelper.NormalizeFourPartVersion(fileVer),
                        prodName,
                        prodVer,
                        copyright,
                        company,
                        originalFileName,
                        comments);

                    this.BeginInvoke((Action)(() =>
                    {
                        _lastCompiledExe = outputExe;
                        btnOpenFolder.Enabled = true;
                        lblStatus.Text = "[SUKSES] " + originalFileName + " berhasil dibuat!";
                        lblStatus.ForeColor = Color.FromArgb(21, 128, 61);

                        string summary = string.Format(
                            "Launcher Nintendo Switch berhasil dikompilasi!\n\n" +
                            "Output File : {0}\n" +
                            "Target Game : {1}\n" +
                            "Ikon        : {2}\n" +
                            "Bahasa      : {3}",
                            outputExe,
                            relativeGamePath,
                            string.IsNullOrEmpty(icoToUse) ? "Tanpa ikon" : (multiRes ? "Multi-Resolusi Hybrid (16-48 DIB + 64-256 PNG)" : Path.GetFileName(icoToUse)),
                            langDisplay
                        );
                        MessageBox.Show(this, summary, "Kompilasi Berhasil", MessageBoxButtons.OK, MessageBoxIcon.Information);
                    }));
                }
                catch (Exception ex)
                {
                    this.BeginInvoke((Action)(() =>
                    {
                        lblStatus.Text = "Terjadi kesalahan saat kompilasi.";
                        lblStatus.ForeColor = Color.FromArgb(185, 28, 28);
                        MessageBox.Show(this, "Error:\n" + ex.Message, "Error Kompilasi", MessageBoxButtons.OK, MessageBoxIcon.Error);
                    }));
                }
                finally
                {
                    try { if (Directory.Exists(tempDir)) Directory.Delete(tempDir, true); } catch { }
                    this.BeginInvoke((Action)(() =>
                    {
                        _isCompiling = false;
                        btnCompile.Enabled = true;
                        btnResetPreset.Enabled = true;
                    }));
                }
            });
            worker.IsBackground = true;
            worker.Start();
        }
    }

    public static class Program
    {
        [STAThread]
        public static void Main(string[] args)
        {
            Run(AppDomain.CurrentDomain.BaseDirectory);
        }

        public static void Run(string rootDir)
        {
            try { NativeMethods.SetProcessDPIAware(); } catch { }
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            Application.Run(new SwitchLauncherCompilerForm(rootDir));
        }
    }
}
'@

    Add-Type -ReferencedAssemblies System.Windows.Forms, System.Drawing -TypeDefinition $csharpSource
    $rootDir = if ($env:LAUNCHER_ROOT_DIR) { $env:LAUNCHER_ROOT_DIR.TrimEnd('\') } else { (Get-Location).Path }
    $exeTarget = if ($env:LAUNCHER_GUI_EXE) { $env:LAUNCHER_GUI_EXE } else { (Join-Path $rootDir 'Launcher_kompilasi.exe') }

    $running = Get-Process -Name 'Launcher_kompilasi' -ErrorAction SilentlyContinue | Where-Object {
        try { $_.MainModule.FileName -ieq $exeTarget } catch { $true }
    }
    if ($running) {
        Write-Host '[ERROR] Launcher_kompilasi.exe sedang berjalan. Tutup aplikasi GUI terlebih dahulu sebelum kompilasi ulang.' -ForegroundColor Red
        exit 1
    }

    $cscPath = [SwitchLauncherCompiler.SwitchCompilerCore]::FindCscPath()
    if (-not $cscPath) {
        Write-Host '[ERROR] Compiler csc.exe (.NET Framework v4.0.30319) tidak ditemukan.' -ForegroundColor Red
        exit 1
    }

    Write-Host '[1/3] Menyiapkan source & ikon multi-resolusi...'
    $tmpDir = Join-Path ([System.IO.Path]::GetTempPath()) ('SwitchGuiRebuild_' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Force -Path $tmpDir | Out-Null
    try {
        $tmpCs = Join-Path $tmpDir 'Switch_kompilasi_gui.cs'
        [System.IO.File]::WriteAllText($tmpCs, $csharpSource, [System.Text.Encoding]::UTF8)

        $icoArg = ''
        $rootPng = Join-Path $rootDir 'icon.png'
        if (Test-Path $rootPng) {
            $tmpIco = Join-Path $tmpDir 'gui_multi.ico'
            [SwitchLauncherCompiler.IconHelper]::ConvertImageToMultiResIco($rootPng, $tmpIco)
            $icoArg = '/win32icon:"' + $tmpIco + '"'
            Write-Host '      Menggunakan ikon dari icon.png (16-256 px).'
        } else {
            Write-Host '      [INFO] icon.png tidak ditemukan, kompilasi tanpa ikon kustom.'
        }

        Write-Host '[2/3] Mengompilasi Launcher_kompilasi.exe...'
        $cscArgs = @('/nologo', '/target:winexe', '/optimize+')
        if ($icoArg) { $cscArgs += $icoArg }
        $cscArgs += @('/out:"' + $exeTarget + '"', '/reference:System.Windows.Forms.dll', '/reference:System.Drawing.dll', '"' + $tmpCs + '"')

        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $cscPath
        $psi.Arguments = ($cscArgs -join ' ')
        $psi.UseShellExecute = $false
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.CreateNoWindow = $true

        $p = [System.Diagnostics.Process]::Start($psi)
        $stdOut = $p.StandardOutput.ReadToEnd()
        $stdErr = $p.StandardError.ReadToEnd()
        $p.WaitForExit()

        if ($p.ExitCode -ne 0) {
            Write-Host '[GAGAL] Terjadi kesalahan saat kompilasi csc.exe:' -ForegroundColor Red
            if ($stdOut) { Write-Host $stdOut }
            if ($stdErr) { Write-Host $stdErr }
            exit 1
        }

        Write-Host '[3/3] Menerapkan properti program Windows...'
        [SwitchLauncherCompiler.VersionResourceHelper]::UpdateExeVersionInfo(
            $exeTarget,
            0x0421,
            'Nintendo Switch Launcher Compiler (Windows GUI)',
            '1.0.0.0',
            'Ryujinx Nintendo Switch Launcher Compiler',
            '1.0.0.0',
            'Copyright (c) 2026',
            'Custom Switch Launcher',
            'Launcher_kompilasi.exe',
            'Standalone Windows GUI Compiler untuk Launcher Nintendo Switch Ryujinx'
        )

        Write-Host ''
        Write-Host '[SUKSES] File "Launcher_kompilasi.exe" berhasil dikompilasi!' -ForegroundColor Green
        Write-Host ('         Lokasi : ' + $exeTarget)
        Write-Host ('         Ukuran : ' + (Get-Item $exeTarget).Length + ' byte')

        if ($env:LAUNCH_AFTER -eq '1') {
            Start-Process -FilePath $exeTarget
        }
    }
    finally {
        Remove-Item -Recurse -Force $tmpDir -ErrorAction SilentlyContinue
    }
}
catch {
    Write-Host ('[ERROR] ' + $_.Exception.Message) -ForegroundColor Red
    exit 1
}
