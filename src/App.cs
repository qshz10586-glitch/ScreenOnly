using System;
using System.Collections.Generic;
using System.Drawing;
using System.Threading.Tasks;
using System.Windows.Forms;

namespace DeskQuiet
{
    internal sealed class Tool
    {
        internal string Title, Code, Headline, Detail, Enable, Disable;
        internal Func<string> Status;
        internal Func<bool, string> Apply;
        internal Func<bool> CanRestore;
        internal Func<string, int> Command;
        internal Label State;
        internal Button Restore;
    }

    internal static partial class Program
    {
        static partial void AddScreen(List<Tool> tools);
        static partial void AddQuiet(List<Tool> tools);
        internal static List<Tool> Tools()
        {
            var list = new List<Tool>();
            AddScreen(list);
            AddQuiet(list);
            return list;
        }

        [STAThread]
        public static int Main(string[] args)
        {
            try
            {
                Application.EnableVisualStyles();
                Application.SetCompatibleTextRenderingDefault(false);
                var tools = Tools();
                if (args.Length > 0)
                {
                    Console.SetOut(new System.IO.StreamWriter(Console.OpenStandardOutput(), new System.Text.UTF8Encoding(false)) { AutoFlush = true });
                    Console.SetError(new System.IO.StreamWriter(Console.OpenStandardError(), new System.Text.UTF8Encoding(false)) { AutoFlush = true });
                    if (args.Length != 1 || tools.Count != 1) return 2;
                    return tools[0].Command(args[0]);
                }
                using (var form = new PanelWindow(tools)) Application.Run(form);
                return 0;
            }
            catch (Exception ex)
            {
                if (args.Length == 0) MessageBox.Show(ex.Message, "Windows", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                else Console.Error.WriteLine(ex.Message);
                return 1;
            }
        }
    }

    internal sealed class PanelWindow : Form
    {
        static readonly Color Ink = Color.FromArgb(21, 42, 57);
        static readonly Color Gray = Color.FromArgb(71, 94, 109);
        static readonly Color Accent = Color.FromArgb(0, 109, 98);
        readonly List<Tool> tools;
        readonly Label footer;
        readonly Timer timer = new Timer { Interval = 2000 };
        bool changing;
        const int WidthPerTool = 406;

        Label Line(int x, int y, int width, int height, string text, float size, Color color, bool bold)
        {
            var l = new Label { Text = text, Font = new Font(Font.FontFamily, size,
                bold ? FontStyle.Bold : FontStyle.Regular), ForeColor = color,
                TextAlign = ContentAlignment.MiddleLeft, UseMnemonic = false };
            l.SetBounds(x, y, width, height);
            Controls.Add(l);
            return l;
        }
        Button ActionButton(Tool tool, int x, int width, bool primary)
        {
            var b = new Button { Text = primary ? tool.Enable : tool.Disable,
                Font = new Font(Font.FontFamily, 10, FontStyle.Bold), Cursor = Cursors.Hand,
                BackColor = primary ? Accent : Color.White, ForeColor = primary ? Color.White : Ink,
                FlatStyle = FlatStyle.Flat, UseVisualStyleBackColor = false };
            b.FlatAppearance.BorderColor = primary ? Accent : Color.FromArgb(193, 207, 214);
            b.SetBounds(x, 225, width, 44);
            b.Click += delegate { Change(tool, primary); };
            Controls.Add(b);
            return b;
        }
        public PanelWindow(List<Tool> modules)
        {
            tools = modules;
            SuspendLayout();
            Font = new Font("Microsoft YaHei UI", 10);
            AutoScaleMode = AutoScaleMode.Dpi;
            AutoScaleDimensions = new SizeF(96, 96);
            Text = tools.Count > 1 ? "息屏与静音" : tools[0].Title;
            ClientSize = new Size(WidthPerTool * tools.Count, 330);
            FormBorderStyle = FormBorderStyle.FixedSingle;
            StartPosition = FormStartPosition.CenterScreen;
            MaximizeBox = false;
            BackColor = Color.White;
            Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
            for (int i = 0; i < tools.Count; ++i)
            {
                Tool t = tools[i];
                int x = i * WidthPerTool + 26;
                if (i > 0) Controls.Add(new Panel { Left = x - 26, Top = 24, Width = 1, Height = 245,
                    BackColor = Color.FromArgb(224, 231, 234) });
                Line(x, 19, 352, 23, t.Code, 9, Accent, true);
                Line(x-2, 45, 354, 45, t.Headline, 18, Ink, true);
                t.State = Line(x, 96, 354, 32, "", 10, Accent, true);
                Line(x, 133, 354, 77, t.Detail, 10, Gray, false);
                ActionButton(t, x, 181, true);
                t.Restore = ActionButton(t, x+193, 161, false);
            }
            footer = Line(0, 290, ClientSize.Width, 40, "关闭窗口后，已启用的设置继续生效。", 9, Gray, false);
            footer.TextAlign = ContentAlignment.MiddleCenter;
            footer.BackColor = Color.FromArgb(242, 247, 247);
            ResumeLayout(true);
            RefreshStatus();
            timer.Tick += delegate { if (!changing) RefreshStatus(); };
            Shown += delegate { timer.Start(); };
            FormClosing += delegate(object s, FormClosingEventArgs e) { if (changing && e.CloseReason == CloseReason.UserClosing) e.Cancel = true; };
        }
        void RefreshStatus()
        {
            foreach (Tool t in tools)
            {
                try { t.State.Text = t.Status(); t.Restore.Enabled = t.CanRestore(); }
                catch (Exception e) { t.State.Text = "状态不可用"; footer.Text = e.Message; }
            }
        }
        async void Change(Tool tool, bool enable)
        {
            if (changing) return;
            changing = true;
            foreach (Control c in Controls) if (c is Button) c.Enabled = false;
            footer.Text = "正在更新设置…";
            try { footer.Text = await Task.Run(() => tool.Apply(enable)); }
            catch (Exception e)
            {
                footer.Text = "请检查当前设置";
                MessageBox.Show(this, e.Message, tool.Title, MessageBoxButtons.OK, MessageBoxIcon.Warning);
            }
            finally
            {
                changing = false;
                foreach (Control c in Controls) if (c is Button) c.Enabled = true;
                RefreshStatus();
            }
        }
        protected override void Dispose(bool disposing)
        {
            if (disposing) timer.Dispose();
            base.Dispose(disposing);
        }
    }
}
