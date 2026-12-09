# t28 locate kind suite (Pester 3.4.0, Windows PowerShell 5.1).
# Run through test.ps1, which builds first and starts a fresh powershell.exe.
# Owner request 2026-12-08: when the Atlas sessionboard's move action focuses a
# terminal tab, that terminal's border blinks RED a few times and is then gone.
# The signal carries kind "locate"; the window is already focused, so there is no
# sound, no steady ring, no tray notice and no re-notification. Every other kind
# keeps today's amber behavior exactly (the regression block at the end).

$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$repoRoot = Split-Path -Parent $here
$coreDll = Join-Path $repoRoot 'bin\TerminalOrganizer.Core.dll'
$appExe = Join-Path $repoRoot 'bin\TerminalOrganizer.App.exe'

# Byte-load keeps the files unlocked so build.ps1 can rebuild while this session runs.
[void][Reflection.Assembly]::Load([IO.File]::ReadAllBytes($coreDll))
[void][Reflection.Assembly]::Load([IO.File]::ReadAllBytes($appExe))

# --- controller fixtures (the AttentionKind rig shape) ---

function New-LocSignal([string]$Event, [string]$Needle, [string]$Kind = $null) {
    $signal = New-Object TerminalOrganizer.Core.Attention.AttentionSignal
    $signal.Version = 1
    $signal.Event = $Event
    $signal.Needle = $Needle
    if (-not [string]::IsNullOrEmpty($Kind)) { $signal.Kind = $Kind }
    return $signal
}

function New-LocPollResult($Accepted = @()) {
    return New-Object TerminalOrganizer.Core.Attention.AttentionPollResult -ArgumentList `
        ([TerminalOrganizer.Core.Attention.AttentionSignal[]]$Accepted), `
        ([TerminalOrganizer.Core.Attention.AttentionRejectedFile[]]@()), `
        ([TerminalOrganizer.Core.Attention.AttentionStaleFile[]]@()), `
        ([TerminalOrganizer.Core.Attention.AttentionIoErrorFile[]]@())
}

function New-LocCandidate([long]$Handle, [string]$Title, [string[]]$Tabs) {
    if ($null -eq $Tabs) { $Tabs = @() }
    return New-Object TerminalOrganizer.Core.Attention.AttentionCandidate -ArgumentList ([IntPtr]$Handle), $Title, $Tabs
}

function New-LocFixture {
    # Two windows carry a session tab that matches needle "JH_ProjectDashboard": the office
    # tab (4101) and the home twin of the same tmux name (4202). Only the foreground one is
    # the window the sessionboard just focused.
    return @(
        (New-LocCandidate 4101 'OC_JH_ProjectDashboard' @('OC_JH_ProjectDashboard', 'OC_Other')),
        (New-LocCandidate 4202 'HC_JH_ProjectDashboard' @('HC_JH_ProjectDashboard'))
    )
}

function Reset-LocRig {
    $script:LocLog = New-Object 'System.Collections.Generic.List[string]'
    $script:LocFactoryCalls = New-Object 'System.Collections.Generic.List[string]'
    $script:LocPanelKinds = New-Object 'System.Collections.Generic.List[string]'
    $script:LocNotices = New-Object 'System.Collections.Generic.List[string]'
    $script:LocSounds = 0
    $script:LocForegroundHandle = [IntPtr]4101
    $script:LocRectFeed = @(100, 200, 900, 700)
    $script:LocNextPoll = New-LocPollResult
    $script:LocNow = [long]1000000
}

function New-LocController([string]$Policy = 'mixed', [int]$Limit = 10) {
    Reset-LocRig
    $poll = [Func[TerminalOrganizer.Core.Attention.AttentionPollResult]]{ param() $script:LocNextPoll }
    $probe = [Func[TerminalOrganizer.Core.Attention.AttentionCandidate[]]]{ param() New-LocFixture }
    $queue = [System.Action[System.Threading.WaitCallback]]{ param($cb) $null = $cb.Invoke($null) }
    $marshal = [System.Action[System.Action]]{ param($a) $a.Invoke() }
    $foreground = [Func[IntPtr]]{ param() $script:LocForegroundHandle }
    $alive = [Func[IntPtr,bool]]{ param($h) $true }
    $minimized = [Func[IntPtr,bool]]{ param($h) $false }
    $rect = [Func[IntPtr,int[]]]{ param($h) $script:LocRectFeed }
    $factory = New-Object TerminalOrganizer.App.AttentionOverlayFactory -ArgumentList `
        ([System.Action[IntPtr,int[]]]{ param($h, $r) $script:LocFactoryCalls.Add('create ' + $h.ToInt64()) }), `
        ([System.Action[IntPtr,int[]]]{ param($h, $r) $script:LocFactoryCalls.Add('restart ' + $h.ToInt64()) }), `
        ([System.Action[IntPtr,int[]]]{ param($h, $r) $script:LocFactoryCalls.Add('tick ' + $h.ToInt64()) }), `
        ([System.Action[IntPtr]]{ param($h) $script:LocFactoryCalls.Add('stop ' + $h.ToInt64()) }), `
        ([System.Action[IntPtr]]{ param($h) $script:LocFactoryCalls.Add('hide ' + $h.ToInt64()) }), `
        ([System.Action[string,string]]{ param($m, $k) $script:LocPanelKinds.Add([string]$k) }), `
        ([System.Action[IntPtr,int[]]]{ param($h, $r) $script:LocFactoryCalls.Add('steady ' + $h.ToInt64()) })
    $log = [System.Action[string]]{ param($line) $script:LocLog.Add($line) }
    $controller = New-Object TerminalOrganizer.App.AttentionController -ArgumentList `
        $poll, $probe, $queue, $marshal, $foreground, $alive, $minimized, $rect, $factory, $log, $null, $true, $Policy, $Limit, $false
    $controller.SetZeroMatchNotice(([System.Action[string,string]]{ param($t, $b) $script:LocNotices.Add($t) }),
        ([Func[long]]{ param() $script:LocNow }))
    $controller.SetAskSound(([System.Action]{ $script:LocSounds++ }), ([Func[long]]{ param() $script:LocNow }))
    return $controller
}

function Get-LocCalls([string]$Verb, [long]$Handle = 4101) {
    return @($script:LocFactoryCalls | Where-Object { $_ -eq ($Verb + ' ' + $Handle) }).Count
}

$constants = [TerminalOrganizer.Core.Attention.AttentionConstants]
$ringStyle = 'TerminalOrganizer.Core.Attention.AttentionRingStyle' -as [type]

Describe 't28 locate ring color: red, while every other kind stays amber' {
    It 'pins the locate ring color to the red #E5484D' {
        $constants::LocateRingColorRgb | Should Be 0xE5484D
    }

    It 'kind locate paints the red ring' {
        ($null -ne $ringStyle) | Should Be $true
        $ringStyle::RingColorRgbForKind('locate') | Should Be 0xE5484D
    }

    It 'regression: ask, info, stop, absent and unknown kinds keep the amber ring #FFBF00' {
        foreach ($kind in @('ask', 'info', 'stop', $null, '', 'warn', 'Locate', 'LOCATE')) {
            $ringStyle::RingColorRgbForKind($kind) | Should Be 0xFFBF00
        }
        $constants::RingColorRgb | Should Be 0xFFBF00
        $constants::RingDimColorRgb | Should Be 0x7F5F00
    }
}

Describe 't28 locate is a short, timed blink on the focused window' {
    It 'pins the locate blink count: an odd number of visible ticks, so the last tick leaves the ring dark' {
        $constants::LocateBlinkTicks | Should Be 7
        ($constants::LocateBlinkTicks % 2) | Should Be 1
    }

    It 'locate rings the focused window although it is the foreground window, then is gone after LocateBlinkTicks' {
        $controller = New-LocController
        $script:LocNextPoll = New-LocPollResult @((New-LocSignal 'notification' 'JH_ProjectDashboard' 'locate'))
        $controller.PollTick()
        Get-LocCalls 'create' | Should Be 1
        $script:LocPanelKinds[-1] | Should BeExactly 'locate'
        for ($i = 0; $i -lt 6; $i++) { $controller.BlinkTick() }
        Get-LocCalls 'tick' | Should Be 6
        Get-LocCalls 'stop' | Should Be 0
        $controller.BlinkTick()
        Get-LocCalls 'tick' | Should Be 7
        Get-LocCalls 'stop' | Should Be 1
        Get-LocCalls 'steady' | Should Be 0
        $script:LocLog[-1] | Should BeExactly 'attention: overlay stopped hwnd=4101 reason=locatecap'
        for ($i = 0; $i -lt 5; $i++) { $controller.BlinkTick() }
        Get-LocCalls 'tick' | Should Be 7
        $controller.Dispose()
    }

    It 'locate rings only the foreground window, never the matching twin in another window' {
        $controller = New-LocController
        $script:LocNextPoll = New-LocPollResult @((New-LocSignal 'notification' 'JH_ProjectDashboard' 'locate'))
        $controller.PollTick()
        Get-LocCalls 'create' 4101 | Should Be 1
        Get-LocCalls 'create' 4202 | Should Be 0
        $controller.Dispose()
    }

    It 'locate rings nothing when the matching window is no longer the foreground window' {
        $controller = New-LocController
        $script:LocForegroundHandle = [IntPtr]9999
        $script:LocNextPoll = New-LocPollResult @((New-LocSignal 'notification' 'JH_ProjectDashboard' 'locate'))
        $controller.PollTick()
        $script:LocFactoryCalls.Count | Should Be 0
        ($script:LocLog -contains 'attention: locate skipped (matched window not in front) needle="JH_ProjectDashboard"') | Should Be $true
        $script:LocNotices.Count | Should Be 0
        $controller.Dispose()
    }

    It 'locate is silent: no ask sound, no tray notice on zero match, no unknown-kind line' {
        $controller = New-LocController
        $script:LocNextPoll = New-LocPollResult @((New-LocSignal 'notification' 'NoSuchSession' 'locate'))
        $controller.PollTick()
        $script:LocSounds | Should Be 0
        $script:LocNotices.Count | Should Be 0
        $script:LocFactoryCalls.Count | Should Be 0
        (@($script:LocLog | Where-Object { $_ -like 'attention: unknown kind*' })).Count | Should Be 0
        ($script:LocLog -contains 'attention: event=notification needle="NoSuchSession" matched=0 (no window; locate, no tray notice)') | Should Be $true
        $controller.Dispose()
    }

    It 'locate still ends early when the user minimizes, moves or closes the window' {
        $controller = New-LocController
        $script:LocNextPoll = New-LocPollResult @((New-LocSignal 'notification' 'JH_ProjectDashboard' 'locate'))
        $controller.PollTick()
        $controller.BlinkTick()
        $script:LocRectFeed = @(150, 250, 950, 750)
        $controller.BlinkTick()
        Get-LocCalls 'stop' | Should Be 1
        $script:LocLog[-1] | Should BeExactly 'attention: overlay stopped hwnd=4101 reason=moved'
        $controller.Dispose()
    }

    It 'locate shows under every event policy (it rides the notification event)' {
        foreach ($policy in @('all', 'notifications', 'mixed')) {
            $controller = New-LocController -Policy $policy
            $script:LocNextPoll = New-LocPollResult @((New-LocSignal 'notification' 'JH_ProjectDashboard' 'locate'))
            $controller.PollTick()
            Get-LocCalls 'create' | Should Be 1
            $controller.Dispose()
        }
    }
}

Describe 't28 regression: ask and info stay amber and unchanged' {
    It 'ask still stops the moment its window is in front (reason=foreground) and plays its sound' {
        $controller = New-LocController
        $script:LocNextPoll = New-LocPollResult @((New-LocSignal 'notification' 'JH_ProjectDashboard' 'ask'))
        $controller.PollTick()
        $script:LocSounds | Should Be 1
        $script:LocPanelKinds[-1] | Should BeExactly 'ask'
        # both matching windows ring for an ask; no foreground filter outside locate
        Get-LocCalls 'create' 4101 | Should Be 1
        Get-LocCalls 'create' 4202 | Should Be 1
        $controller.BlinkTick()
        ($script:LocLog -contains 'attention: overlay stopped hwnd=4101 reason=foreground') | Should Be $true
        $controller.Dispose()
    }

    It 'ask on a background window blinks with no cap' {
        $controller = New-LocController
        $script:LocForegroundHandle = [IntPtr]9999
        $script:LocNextPoll = New-LocPollResult @((New-LocSignal 'notification' 'JH_ProjectDashboard' 'ask'))
        $controller.PollTick()
        for ($i = 0; $i -lt 30; $i++) { $controller.BlinkTick() }
        Get-LocCalls 'tick' | Should Be 30
        Get-LocCalls 'stop' | Should Be 0
        Get-LocCalls 'steady' | Should Be 0
        $controller.Dispose()
    }

    It 'info on a background window still caps to the steady dim ring, never a removal' {
        $controller = New-LocController
        $controller.SetInfoVisibleSeconds(1)
        $script:LocForegroundHandle = [IntPtr]9999
        $script:LocNextPoll = New-LocPollResult @((New-LocSignal 'notification' 'JH_ProjectDashboard' 'info'))
        $controller.PollTick()
        $controller.BlinkTick()
        Get-LocCalls 'steady' | Should Be 0
        $controller.BlinkTick()
        Get-LocCalls 'steady' | Should Be 1
        Get-LocCalls 'stop' | Should Be 0
        $controller.Dispose()
    }

    It 'a zero-match ask still raises the tray notice (locate silence is scoped to locate)' {
        $controller = New-LocController
        $script:LocNextPoll = New-LocPollResult @((New-LocSignal 'notification' 'NoSuchSession' 'ask'))
        $controller.PollTick()
        $script:LocNotices.Count | Should Be 1
        $controller.Dispose()
    }
}

Describe 't28 review F1: the live overlay paints the kind-scoped ring color' {
    # The suite factories are fakes, so the red on screen is pinned by source text (the
    # OverlayText.Tests.ps1 style): both live twins recolor the form from the published
    # kind, and OnPaint uses that color unless the ring went steady.
    $overlaySrc = [IO.File]::ReadAllText((Join-Path $repoRoot 'src\TerminalOrganizer.App\AttentionOverlay.cs'))

    It 'the create and restart twins both recolor the form through the pure kind mapper (exactly twice)' {
        $call = 'form.SetRingColor(AttentionRingStyle.RingColorRgbForKind(panelKind));'
        ([regex]::Matches($overlaySrc, [regex]::Escape($call))).Count | Should Be 2
    }

    It 'the create twin recolors right after constructing the form' {
        $overlaySrc | Should Match 'new AttentionOverlayForm\(target, rect, mode\(\)\);\s*(//[^\r\n]*\s*)*form\.SetRingColor\(AttentionRingStyle\.RingColorRgbForKind\(panelKind\)\);'
    }

    It 'OnPaint paints the bright ring color, or the dim color once steady' {
        $overlaySrc.Contains('int rgb = dim ? AttentionConstants.RingDimColorRgb : ringRgb;') | Should Be $true
        $overlaySrc.Contains('int rgb = dim ? AttentionConstants.RingDimColorRgb : AttentionConstants.RingColorRgb;') | Should Be $false
    }
}

Describe 't28 review F5: a locate leaves asks alone' {
    It 'an amber ask ring on another matching window is never restarted, stopped or recolored by a locate' {
        $controller = New-LocController
        $script:LocForegroundHandle = [IntPtr]9999
        $script:LocNextPoll = New-LocPollResult @((New-LocSignal 'notification' 'JH_ProjectDashboard' 'ask'))
        $controller.PollTick()
        Get-LocCalls 'create' 4202 | Should Be 1
        # the owner clicks move: 4101 comes to the front (its ask ring stops on focus), then the locate arrives
        $script:LocForegroundHandle = [IntPtr]4101
        $controller.BlinkTick()
        $script:LocNextPoll = New-LocPollResult @((New-LocSignal 'notification' 'JH_ProjectDashboard' 'locate'))
        $controller.PollTick()
        $script:LocNextPoll = New-LocPollResult
        $ticksBefore = Get-LocCalls 'tick' 4202
        for ($i = 0; $i -lt 12; $i++) { $controller.BlinkTick() }
        Get-LocCalls 'create' 4101 | Should Be 2
        ($script:LocLog -contains 'attention: overlay stopped hwnd=4101 reason=locatecap') | Should Be $true
        Get-LocCalls 'restart' 4202 | Should Be 0
        Get-LocCalls 'stop' 4202 | Should Be 0
        Get-LocCalls 'steady' 4202 | Should Be 0
        (Get-LocCalls 'tick' 4202) - $ticksBefore | Should Be 12
        $controller.Dispose()
    }

    It 'a pending zero-match ask on the same session survives a locate and is still re-announced' {
        $controller = New-LocController
        $script:LocNextPoll = New-LocPollResult @((New-LocSignal 'notification' 'NoSuchSession' 'ask'))
        $controller.PollTick()
        $script:LocNotices.Count | Should Be 1
        $script:LocNextPoll = New-LocPollResult @((New-LocSignal 'notification' 'NoSuchSession' 'locate'))
        $controller.PollTick()
        $script:LocNotices.Count | Should Be 1
        $script:LocNextPoll = New-LocPollResult
        $script:LocNow += 300000
        $controller.PollTick()
        $renotify = @($script:LocLog | Where-Object { $_ -like 'attention: ask re-notify*' })
        $renotify.Count | Should Be 1
        $renotify[0] | Should BeExactly 'attention: ask re-notify needle="NoSuchSession" waited=5m'
        $script:LocNotices.Count | Should Be 2
        $controller.Dispose()
    }
}
