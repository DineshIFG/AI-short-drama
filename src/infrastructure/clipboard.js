import { spawn } from 'node:child_process';

/**
 * Copy text to the system clipboard. Returns true on success.
 * Windows uses PowerShell Set-Clipboard (keeps Unicode intact; "clip" breaks it).
 */
export function copyToClipboard(text) {
  const attempts =
    process.platform === 'win32'
      ? [['powershell', ['-NoProfile', '-Command', '[Console]::InputEncoding=[Text.Encoding]::UTF8; Set-Clipboard -Value ([Console]::In.ReadToEnd())']]]
      : process.platform === 'darwin'
        ? [['pbcopy', []]]
        : [
            ['xclip', ['-selection', 'clipboard']],
            ['wl-copy', []],
          ];

  const tryOne = ([cmd, args]) =>
    new Promise((resolve) => {
      try {
        const child = spawn(cmd, args, { stdio: ['pipe', 'ignore', 'ignore'] });
        child.on('error', () => resolve(false));
        child.on('close', (code) => resolve(code === 0));
        child.stdin.end(text, 'utf8');
      } catch {
        resolve(false);
      }
    });

  return attempts.reduce((p, a) => p.then((ok) => ok || tryOne(a)), Promise.resolve(false));
}
