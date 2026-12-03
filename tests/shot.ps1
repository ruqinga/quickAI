param($rectFile, $png)
Add-Type -AssemblyName System.Drawing
Add-Type 'using System.Runtime.InteropServices; public class D { [DllImport("user32.dll")] public static extern bool SetProcessDPIAware(); }'
[D]::SetProcessDPIAware() | Out-Null
$r = (Get-Content $rectFile).Split(' ') | % { [int]$_ }
$b = New-Object System.Drawing.Bitmap $r[2], $r[3]
$g = [System.Drawing.Graphics]::FromImage($b)
$g.CopyFromScreen($r[0], $r[1], 0, 0, $b.Size)
$b.Save($png)
