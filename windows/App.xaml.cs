using System;
using System.Linq;
using System.Threading;
using System.Windows;
using Forms = System.Windows.Forms;

namespace Keytone
{
    public partial class App : Application
    {
        private Mutex single;
        private Forms.NotifyIcon tray;
        private MainWindow window;
        private Model model;

        protected override void OnStartup(StartupEventArgs e)
        {
            base.OnStartup(e);
            if (e.Args.Length == 2 && e.Args[0].StartsWith("--test-"))
            {
                Shutdown(Tests.Run(e.Args[0], e.Args[1]) ? 0 : 1);
                return;
            }
            var show = new EventWaitHandle(false, EventResetMode.AutoReset, "Keytone.Show");
            single = new Mutex(true, "Keytone.Single", out var first);
            if (!first)
            {
                show.Set();  // Already running: bring its window up instead.
                Shutdown();
                return;
            }
            model = new Model();
            model.Listen();
            model.SetLoginDefault();
            MakeTray();
            ThreadPool.RegisterWaitForSingleObject(show, (s, t) => Dispatcher.BeginInvoke(new Action(Open)), null, -1, false);
            // Started with Windows: stay in the tray.
            if (!e.Args.Contains("--tray")) Open();
        }

        private void Open()
        {
            if (window == null)
            {
                window = new MainWindow(model);
                window.Closing += (s, e) => { e.Cancel = true; window.Hide(); };
            }
            window.Show();
            if (window.WindowState == WindowState.Minimized) window.WindowState = WindowState.Normal;
            window.Activate();
        }

        private void MakeTray()
        {
            var enable = new Forms.ToolStripMenuItem("", null, (s, e) => model.Enabled = !model.Enabled);
            var choose = new Forms.ToolStripMenuItem("", null, (s, e) => Open());
            var quit = new Forms.ToolStripMenuItem("", null, (s, e) => { tray.Visible = false; Shutdown(); });
            var menu = new Forms.ContextMenuStrip();
            menu.Items.AddRange(new Forms.ToolStripItem[] { enable, choose, new Forms.ToolStripSeparator(), quit });
            void Label()
            {
                enable.Text = model.Text("enable");
                enable.Checked = model.Enabled;
                choose.Text = model.Text("choose");
                quit.Text = model.Text("quit");
            }
            Label();
            menu.Opening += (s, e) => Label();
            tray = new Forms.NotifyIcon
            {
                Icon = new System.Drawing.Icon(System.IO.Path.Combine(Catalog.Folder, "Keytone.ico"), Forms.SystemInformation.SmallIconSize),
                Text = "Keytone", ContextMenuStrip = menu, Visible = true,
            };
            tray.MouseClick += (s, e) => { if (e.Button == Forms.MouseButtons.Left) Open(); };
        }

        protected override void OnExit(ExitEventArgs e)
        {
            tray?.Dispose();
            base.OnExit(e);
        }
    }
}
