using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

namespace TelegramDesktopBot {
    public class Session {
        public int Id;
        public int State;
        public int Flags = -1;
        public string User;
        public string Domain;
        public long LogonTime;
        public bool Console;
    }
    public static class Sessions {
        [StructLayout(LayoutKind.Sequential)]
        struct Entry { public int Id; public IntPtr Name; public int State; }
        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        struct Info1 {
            public uint Id;
            public int State;
            public int Flags;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 33)] public string Station;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 21)] public string User;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 18)] public string Domain;
            public long Logon, Connect, Disconnect, LastInput, Current;
            public uint IncomingBytes, OutgoingBytes, IncomingFrames, OutgoingFrames, IncomingCompressed, OutgoingCompressed;
        }
        [StructLayout(LayoutKind.Sequential)]
        struct InfoEx { public uint Level; public Info1 Data; }
        [DllImport("wtsapi32.dll", EntryPoint = "WTSEnumerateSessionsW", SetLastError = true)]
        static extern bool Enumerate(IntPtr server, int reserved, int version, out IntPtr data, out int count);
        [DllImport("wtsapi32.dll", EntryPoint = "WTSQuerySessionInformationW", SetLastError = true)]
        static extern bool Query(IntPtr server, int id, int infoClass, out IntPtr data, out int bytes);
        [DllImport("wtsapi32.dll")] static extern void WTSFreeMemory(IntPtr data);
        [DllImport("kernel32.dll")] static extern uint WTSGetActiveConsoleSessionId();
        static string ReadString(int id, int field) {
            IntPtr data; int bytes;
            if (!Query(IntPtr.Zero, id, field, out data, out bytes)) return "";
            try { return Marshal.PtrToStringUni(data) ?? ""; }
            finally { WTSFreeMemory(data); }
        }
        public static Session[] Read() {
            IntPtr data; int count;
            if (!Enumerate(IntPtr.Zero, 0, 1, out data, out count))
                throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
            var result = new List<Session>();
            try {
                for (int i = 0; i < count; i++) {
                    var entry = (Entry)Marshal.PtrToStructure(IntPtr.Add(data, i * Marshal.SizeOf(typeof(Entry))), typeof(Entry));
                    var user = ReadString(entry.Id, 5);
                    if (String.IsNullOrEmpty(user)) continue;
                    var session = new Session { Id = entry.Id, State = entry.State, User = user,
                        Domain = ReadString(entry.Id, 7), Console = entry.Id == WTSGetActiveConsoleSessionId() };
                    IntPtr info; int bytes;
                    if (Query(IntPtr.Zero, entry.Id, 25, out info, out bytes)) {
                        try {
                            if (bytes >= Marshal.SizeOf(typeof(InfoEx))) {
                                var ex = (InfoEx)Marshal.PtrToStructure(info, typeof(InfoEx));
                                if (ex.Level == 1) { session.Flags = ex.Data.Flags; session.LogonTime = ex.Data.Logon; }
                            }
                        } finally { WTSFreeMemory(info); }
                    }
                    result.Add(session);
                }
            } finally { WTSFreeMemory(data); }
            return result.ToArray();
        }
    }
}
