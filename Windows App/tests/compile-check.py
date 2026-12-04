"""Compile Windows app/media fixtures on any .NET SDK host; does not run or package them.

Uses existing local toolchain/reference paths only. No downloads or profile changes.
Native Windows build-app.ps1/test-app.ps1 remain the authoritative runtime checks.
"""
import argparse
import os
from pathlib import Path
import subprocess

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--dotnet', type=Path, required=True)
parser.add_argument('--compiler', type=Path, required=True, help='Roslyn csc.dll')
parser.add_argument('--framework-refs', type=Path, required=True, help='net48 reference assembly directory')
parser.add_argument('--webview-refs', type=Path, required=True, help='WebView2 lib/net462 directory')
parser.add_argument('--output', type=Path, required=True)
args = parser.parse_args()
root = Path(__file__).resolve().parents[2]
windows = root / 'Windows App'
output = args.output.resolve()
output.mkdir(parents=True, exist_ok=True)
names = ['mscorlib', 'System', 'System.Core', 'System.Drawing', 'System.Net.Http',
         'System.Web.Extensions', 'System.Windows.Forms', 'Microsoft.CSharp', 'System.Security',
         'System.IO.Compression', 'System.IO.Compression.FileSystem', 'System.Xml', 'System.Xml.Linq',
         'Microsoft.VisualBasic']
refs = [args.framework_refs.resolve() / (name + '.dll') for name in names]
webview = [args.webview_refs.resolve() / ('Microsoft.Web.WebView2.' + name + '.dll')
           for name in ['Core', 'WinForms']]
for path in [args.dotnet, args.compiler, *refs, *webview]:
    if not path.is_file():
        parser.error('Missing local tool/reference: ' + str(path))
env = dict(os.environ, DOTNET_CLI_TELEMETRY_OPTOUT='1', DOTNET_SKIP_FIRST_TIME_EXPERIENCE='1', DOTNET_NOLOGO='1')
common = [str(args.dotnet.resolve()), str(args.compiler.resolve()), '/nologo', '/noconfig',
          '/nostdlib+', '/langversion:5', '/codepage:65001']

def compile_target(name, target, sources, references):
    command = common + ['/target:' + target, '/out:' + str(output / name)]
    command += ['/reference:' + str(p) for p in references] + [str(p) for p in sources]
    subprocess.run(command, cwd=root, env=env, check=True)
    print('PASS compile only: ' + name, flush=True)

compile_target('UpdateFlowChecks.exe', 'exe', [windows / name for name in
               ['tests/UpdateFlowChecks.cs', 'StartupUpdateCheck.cs', 'WindowsAppUpdateFlow.cs', 'AppRelease.cs']], refs)
compile_target('MediaChecks.exe', 'exe', [windows / 'tests/MediaChecks.cs',
               *sorted(windows.glob('WindowsMedia*.cs')), windows / 'WindowsLosslessAudio.cs'], refs)
compile_target('iTool-compile-check.exe', 'winexe',
               [p for p in sorted(windows.glob('*.cs')) if not p.stem.endswith('Checks')], refs + webview)
