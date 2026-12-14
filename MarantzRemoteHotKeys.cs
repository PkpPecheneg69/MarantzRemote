using System;
using System.Collections.Generic;
using System.Collections.Concurrent;
using System.ComponentModel;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Windows.Forms;

namespace MarantzRemote.Interop
{
    // Ctrl+Alt shortcuts retained as optional alternatives.
    public sealed class MarantzRemoteHotKeys : NativeWindow, IDisposable
    {
        private const int WM_HOTKEY = 0x0312;
        private const uint MOD_ALT = 0x0001;
        private const uint MOD_CONTROL = 0x0002;
        private const uint MOD_NOREPEAT = 0x4000;
        private readonly Action<int> callback;
        private readonly List<int> registered = new List<int>();
        public readonly List<string> Failures = new List<string>();

        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool RegisterHotKey(IntPtr hWnd, int id, uint modifiers, uint virtualKey);
        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool UnregisterHotKey(IntPtr hWnd, int id);

        public MarantzRemoteHotKeys(Action<int> action)
        {
            callback = action;
            CreateHandle(new CreateParams());
            Register(1, (uint)Keys.Up, "Ctrl+Alt+Flèche haut");
            Register(2, (uint)Keys.Down, "Ctrl+Alt+Flèche bas");
            Register(3, (uint)Keys.M, "Ctrl+Alt+M");
        }

        private void Register(int id, uint key, string label)
        {
            if (RegisterHotKey(Handle, id, MOD_CONTROL | MOD_ALT | MOD_NOREPEAT, key))
                registered.Add(id);
            else
                Failures.Add(label);
        }

        protected override void WndProc(ref Message m)
        {
            if (m.Msg == WM_HOTKEY)
            {
                try { if (callback != null) callback(m.WParam.ToInt32()); }
                catch { }
                m.Result = IntPtr.Zero;
                return;
            }
            base.WndProc(ref m);
        }

        public void Dispose()
        {
            foreach (int id in registered) UnregisterHotKey(Handle, id);
            registered.Clear();
            DestroyHandle();
        }
    }

    // Optional low-level hook for the keyboard's dedicated multimedia keys.
    // The native hook thread only enqueues key IDs. PowerShell drains the queue
    // from its WinForms UI timer, avoiding cross-thread PowerShell callbacks.
    public sealed class MarantzMediaKeyHook : IDisposable
    {
        private const int WH_KEYBOARD_LL = 13;
        private const int WM_KEYDOWN = 0x0100;
        private const int WM_KEYUP = 0x0101;
        private const int WM_SYSKEYDOWN = 0x0104;
        private const int WM_SYSKEYUP = 0x0105;
        private const int VK_VOLUME_MUTE = 0xAD;
        private const int VK_VOLUME_DOWN = 0xAE;
        private const int VK_VOLUME_UP = 0xAF;

        private delegate IntPtr LowLevelKeyboardProc(int nCode, IntPtr wParam, IntPtr lParam);

        [DllImport("user32.dll", SetLastError = true)]
        private static extern IntPtr SetWindowsHookEx(int idHook, LowLevelKeyboardProc callback, IntPtr module, uint threadId);
        [DllImport("user32.dll", SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool UnhookWindowsHookEx(IntPtr hook);
        [DllImport("user32.dll")]
        private static extern IntPtr CallNextHookEx(IntPtr hook, int nCode, IntPtr wParam, IntPtr lParam);
        [DllImport("kernel32.dll", CharSet = CharSet.Auto, SetLastError = true)]
        private static extern IntPtr GetModuleHandle(string moduleName);

        private readonly ConcurrentQueue<int> pendingActions = new ConcurrentQueue<int>();
        private readonly LowLevelKeyboardProc hookProc;
        private readonly HashSet<int> keysCurrentlyDown = new HashSet<int>();
        private readonly Dictionary<int, long> lastDownTimestamp = new Dictionary<int, long>();
        private readonly Dictionary<int, long> lastAcceptedTimestamp = new Dictionary<int, long>();
        private static readonly long ReArmAfterTicks = Stopwatch.Frequency * 180L / 1000L;
        private static readonly long MinimumVolumePulseSpacingTicks = Stopwatch.Frequency * 55L / 1000L;
        private IntPtr hookHandle = IntPtr.Zero;

        public bool VolumeUpEnabled { get; set; }
        public bool VolumeDownEnabled { get; set; }
        public bool MuteEnabled { get; set; }

        public MarantzMediaKeyHook()
        {
            hookProc = HookCallback;
            hookHandle = SetWindowsHookEx(WH_KEYBOARD_LL, hookProc, GetModuleHandle(null), 0);
            if (hookHandle == IntPtr.Zero)
                throw new Win32Exception(Marshal.GetLastWin32Error(), "Impossible d'installer le crochet clavier multimédia.");
        }

        private IntPtr HookCallback(int nCode, IntPtr wParam, IntPtr lParam)
        {
            if (nCode >= 0)
            {
                int message = wParam.ToInt32();
                bool isKeyDown = message == WM_KEYDOWN || message == WM_SYSKEYDOWN;
                bool isKeyUp = message == WM_KEYUP || message == WM_SYSKEYUP;

                if (isKeyDown || isKeyUp)
                {
                    int virtualKey = Marshal.ReadInt32(lParam);
                    int actionId = 0;
                    bool enabled = false;

                    if (virtualKey == VK_VOLUME_UP) { actionId = 4; enabled = VolumeUpEnabled; }
                    else if (virtualKey == VK_VOLUME_DOWN) { actionId = 5; enabled = VolumeDownEnabled; }
                    else if (virtualKey == VK_VOLUME_MUTE) { actionId = 6; enabled = MuteEnabled; }

                    if (actionId != 0)
                    {
                        // A keyboard can emit many WM_KEYDOWN messages while a key
                        // remains logically held (auto-repeat). A rotary volume encoder
                        // may expose those repeats as a long burst. Count only the first
                        // down transition, then re-arm on key-up. If a driver omits the
                        // key-up, a quiet gap of 180 ms safely re-arms the next detent.
                        if (isKeyUp)
                        {
                            keysCurrentlyDown.Remove(virtualKey);
                            lastDownTimestamp.Remove(virtualKey);
                        }
                        else if (enabled)
                        {
                            long now = Stopwatch.GetTimestamp();
                            long previous;
                            bool hasPrevious = lastDownTimestamp.TryGetValue(virtualKey, out previous);
                            bool quietGap = !hasPrevious || (now - previous) >= ReArmAfterTicks;
                            bool firstDown = !keysCurrentlyDown.Contains(virtualKey);

                            if (firstDown || quietGap)
                            {
                                long lastAccepted;
                                bool tooSoon = (actionId == 4 || actionId == 5) &&
                                    lastAcceptedTimestamp.TryGetValue(virtualKey, out lastAccepted) &&
                                    (now - lastAccepted) < MinimumVolumePulseSpacingTicks;

                                if (!tooSoon)
                                {
                                    pendingActions.Enqueue(actionId);
                                    if (actionId == 4 || actionId == 5)
                                        lastAcceptedTimestamp[virtualKey] = now;
                                }
                            }

                            keysCurrentlyDown.Add(virtualKey);
                            lastDownTimestamp[virtualKey] = now;
                        }

                        if (enabled)
                        {
                            // Suppress both transitions so Windows does not also
                            // change its own master volume for mapped keys.
                            return new IntPtr(1);
                        }
                    }
                }
            }
            return CallNextHookEx(hookHandle, nCode, wParam, lParam);
        }

        // Called by the PowerShell WinForms timer on the UI thread.
        public int[] DrainActions()
        {
            List<int> actions = new List<int>();
            int actionId;
            while (pendingActions.TryDequeue(out actionId))
                actions.Add(actionId);
            return actions.ToArray();
        }

        public void Dispose()
        {
            if (hookHandle != IntPtr.Zero)
            {
                UnhookWindowsHookEx(hookHandle);
                hookHandle = IntPtr.Zero;
            }
            keysCurrentlyDown.Clear();
            lastDownTimestamp.Clear();
            lastAcceptedTimestamp.Clear();
            GC.KeepAlive(hookProc);
        }
    }
}
