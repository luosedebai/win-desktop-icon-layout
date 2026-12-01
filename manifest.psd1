@{
    ProjectName        = 'win-desktop-icon-layout'
    Version            = '1.0.0'
    Description        = 'Save, restore and re-arrange Windows desktop icon positions through the desktop ListView.'
    Author             = 'luosedebai'
    License            = 'MIT'
    ProjectUri         = 'https://github.com/luosedebai/win-desktop-icon-layout'
    PowerShellVersion  = '5.1'
    Platform           = 'Windows 10, Windows 11'
    EntryPoint         = 'DesktopSnapshot.ps1'
    Files              = @(
        'DesktopLayout.ps1'
        'DesktopSnapshot.ps1'
        'layout_rules.json'
        'README.md'
        'LICENSE'
    )
}
