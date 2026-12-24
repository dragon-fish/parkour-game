# What Godot cannot ask of Windows itself, one command a line on stdin:
#   give <window>  the keyboard, which no program may take for itself
#   hide <window>  off the taskbar and out of Alt+Tab, still running and drawing
#   show <window>  back on both
#   start <exe>|<arguments>  a program whose first window is born hidden, answers "pid <n>",
#                  and "gone" when it ends.
#                  Godot pulls a new window back onto the screen however far off it was asked
#                  for, so asking for a far position hides nothing until a script runs.
#   free 0         answers "free" to the stage once no mouse button is held
# DO NOT send hide or show for a window whose program is busy: the call waits for it.
# In the real game this is a small native plugin.
param($Log, $Port, [int[]]$Buttons = @(1, 2))
Add-Type 'using System;using System.Runtime.InteropServices;
[ComImport,Guid("56FDF342-FD6D-11d0-958A-006097C9A090"),InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]public interface ITaskbarList{void HrInit();void AddTab(IntPtr h);void DeleteTab(IntPtr h);void ActivateTab(IntPtr h);void SetActiveAlt(IntPtr h);}
[ComImport,Guid("56FDF344-FD6D-11d0-958A-006097C9A090")]public class TaskbarList{}
public class F{
[DllImport("user32")]public static extern IntPtr GetForegroundWindow();
[DllImport("user32")]public static extern short GetAsyncKeyState(int k);
[DllImport("user32")]static extern uint GetWindowThreadProcessId(IntPtr h,IntPtr p);
[DllImport("user32")]static extern bool AttachThreadInput(uint a,uint b,bool on);
[DllImport("user32")]static extern bool SetForegroundWindow(IntPtr h);
[DllImport("user32")]static extern bool BringWindowToTop(IntPtr h);
[DllImport("kernel32")]static extern uint GetCurrentThreadId();
[DllImport("user32")]public static extern bool ShowWindow(IntPtr h,int c);
[DllImport("user32",EntryPoint="GetWindowLongPtrW")]static extern IntPtr Get(IntPtr h,int i);
[DllImport("user32",EntryPoint="SetWindowLongPtrW")]static extern IntPtr Set(IntPtr h,int i,IntPtr v);
public static void Mourn(System.Diagnostics.Process p,int port){var t=new System.Threading.Thread(()=>{p.WaitForExit();var b=System.Text.Encoding.UTF8.GetBytes("gone");new System.Net.Sockets.UdpClient().Send(b,b.Length,"127.0.0.1",port);});t.IsBackground=true;t.Start();}
static ITaskbarList bar;
public static bool Give(IntPtr h){uint me=GetCurrentThreadId(),it=GetWindowThreadProcessId(GetForegroundWindow(),IntPtr.Zero);
AttachThreadInput(me,it,true);BringWindowToTop(h);SetForegroundWindow(h);AttachThreadInput(me,it,false);return GetForegroundWindow()==h;}
public static bool Listed(IntPtr h,bool on){if(bar==null){bar=(ITaskbarList)new TaskbarList();bar.HrInit();}
long s=(long)Get(h,-20);s=on?s&~0x80L:s|0x80L;Set(h,-20,(IntPtr)s);if(on)bar.AddTab(h);else bar.DeleteTab(h);return (((long)Get(h,-20)&0x80)==0)==on;}}'
$udp = New-Object Net.Sockets.UdpClient
function Tell($t) { $b = [Text.Encoding]::UTF8.GetBytes($t); [void]$udp.Send($b, $b.Length, '127.0.0.1', [int]$Port) }
function Start-Unseen($l) { $exe, $a = $l.Split('|', 2); $i = New-Object Diagnostics.ProcessStartInfo $exe, $a
 $i.UseShellExecute = $true; $i.WindowStyle = 'Hidden'; $p = [Diagnostics.Process]::Start($i); [F]::Mourn($p, [int]$Port); Tell "pid $($p.Id)" }
function Free { while ($Buttons | ? { [F]::GetAsyncKeyState($_) -lt 0 }) { Start-Sleep -Milliseconds 15 }
 Tell 'free'; $true }
Set-Content $Log 'helper ready'
while(($l=[Console]::In.ReadLine()) -ne $null){ if($l.StartsWith('start ')){ Start-Unseen $l.Substring(6) } elseif($l){ $w=[Diagnostics.Stopwatch]::StartNew(); $c,$n=$l.Split(' '); $h=[IntPtr][long]$n
 try{ $ok=switch($c){ give{[F]::Give($h)} hide{$r=[F]::Listed($h,$false);[void][F]::ShowWindow($h,8);$r} show{[F]::Listed($h,$true)} free{Free} } }catch{ $ok="$_" }
 Add-Content $Log "$([math]::Round((([DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()) % 1000000)/1000,2)) $l ok=$ok $($w.ElapsedMilliseconds) ms" } }
