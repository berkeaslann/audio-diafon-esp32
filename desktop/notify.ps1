# Diafon Windows notification. Input: JSON in the DIAFON_INPUT environment variable (texts never reach the command line).
$ErrorActionPreference = 'Stop'
$in = $env:DIAFON_INPUT | ConvertFrom-Json
$id = 'Home.Diafon'; $key = "HKCU:\Software\Classes\AppUserModelId\$id"
if (-not (Test-Path $key)) { New-Item $key -Force | Out-Null; New-ItemProperty $key -Name DisplayName -Value 'Diafon' -Force | Out-Null }
[void][Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime]
[void][Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime]
$escape = { param($t) [Security.SecurityElement]::Escape([string]$t) }
$isCall = $in.event -eq 'call'
$url = & $escape $in.url
$buttons = if ($isCall) { $label = if ($in.door) { [string][char]0x41 + [char]0xE7 } else { 'Bak' }; "<actions><action content=`"$label`" activationType=`"protocol`" arguments=`"$url`"/><action content=`"Kapat`" activationType=`"system`" arguments=`"dismiss`"/></actions>" } else { '' }
$audio = if ($isCall) { '<audio src="ms-winsoundevent:Notification.Looping.Call2" loop="true"/>' } else { '<audio silent="true"/>' }
$attributes = if ($isCall) { "scenario=`"incomingCall`" activationType=`"protocol`" launch=`"$url`"" } else { '' }
$xml = [Windows.Data.Xml.Dom.XmlDocument]::new()
$xml.LoadXml("<toast $attributes><visual><binding template=`"ToastGeneric`"><text>$(& $escape $in.title)</text><text>$(& $escape $in.text)</text></binding></visual>$buttons$audio</toast>")
$toast = [Windows.UI.Notifications.ToastNotification]::new($xml); $toast.Tag = 'diafon'; $toast.Group = 'diafon'
$toast.ExpirationTime = [DateTimeOffset]::Now.AddMinutes($(if ($isCall) { 2 } else { 30 }))
[Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($id).Show($toast)
