using System.Drawing;
using System.Windows.Forms;

namespace ToolDriveOffline
{
    internal static class WindowsAppUpdatePrompt
    {
        internal static bool Confirm(Form owner, string version)
        {
            using (var dialog = new Form {
                Text = "iTool update", Icon = owner.Icon, FormBorderStyle = FormBorderStyle.FixedDialog,
                StartPosition = FormStartPosition.CenterParent, MinimizeBox = false, MaximizeBox = false,
                ShowInTaskbar = false, AutoScaleMode = AutoScaleMode.Dpi, AutoSize = true,
                AutoSizeMode = AutoSizeMode.GrowAndShrink, Font = SystemFonts.MessageBoxFont
            })
            {
                var layout = new TableLayoutPanel { AutoSize = true, Padding = new Padding(16), ColumnCount = 1, RowCount = 2 };
                var message = new Label { AutoSize = true, MaximumSize = new Size(360, 0),
                    Text = "iTool " + version + " is available. Update now to download it and restart iTool?" };
                var buttons = new FlowLayoutPanel { AutoSize = true, FlowDirection = FlowDirection.RightToLeft,
                    Anchor = AnchorStyles.Right, Margin = new Padding(0, 16, 0, 0) };
                var later = new Button { Text = "Later", AutoSize = true, DialogResult = DialogResult.Cancel };
                var update = new Button { Text = "Update and restart", AutoSize = true, DialogResult = DialogResult.OK };
                buttons.Controls.Add(update);
                buttons.Controls.Add(later);
                layout.Controls.Add(message, 0, 0);
                layout.Controls.Add(buttons, 0, 1);
                dialog.Controls.Add(layout);
                dialog.AcceptButton = update;
                dialog.CancelButton = later;
                return dialog.ShowDialog(owner) == DialogResult.OK;
            }
        }
    }
}
