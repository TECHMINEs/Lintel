/* How the Windows app is packed. The icon, the page and four small files; everything else is Electron. */
export default {
  appId: 'io.github.techmines.storey',
  productName: 'Storey',
  copyright: '© 2026 Pranav Jangid, TECHMINES',
  directories: { output: 'out', buildResources: '.' },
  electronVersion: '45.8.2',
  files: ['main.mjs', 'message.mjs', 'preload.cjs', 'icon.ico', 'package.json', '!node_modules/**'],
  extraResources: [{ from: '../Storey.html', to: 'Storey.html' }, { from: '../docs/licences/pdfjs.txt', to: 'pdfjs.txt' }],
  asar: true,
  npmRebuild: false,
  // On a Mac with an Apple chip only the newer installer builder runs. On Windows that one fails, and the usual one works.
  ...(process.platform === 'win32' ? {} : { toolsets: { nsis: '1.2.1' } }),
  // The program is only itself: it can't be started as a bare Node, takes no switches from outside, and runs nothing but its own sealed package.
  electronFuses: { runAsNode: false, enableNodeOptionsEnvironmentVariable: false, enableNodeCliInspectArguments: false, enableEmbeddedAsarIntegrityValidation: true, onlyLoadAppFromAsar: true },
  publish: null,
  electronLanguages: ['en', 'en-GB', 'en-US', 'hi'],
  fileAssociations: [{ ext: 'storey', name: 'Storey project', description: 'Storey project', icon: 'icon.ico', role: 'Editor' }],
  win: { icon: 'icon.ico', target: [{ target: 'nsis', arch: ['x64'] }], signExecutable: false },
  nsis: {
    // One click, for the person who installs it, without an administrator.
    oneClick: true,
    perMachine: false,
    createDesktopShortcut: true,
    createStartMenuShortcut: true,
    shortcutName: 'Storey',
    // Taking the program away never takes away what was drawn with it.
    deleteAppDataOnUninstall: false,
    artifactName: 'Storey-Setup-${version}-x64.exe',
  },
};
