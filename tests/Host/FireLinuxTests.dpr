program FireLinuxTests;

uses
  System.SysUtils, FireLinux.Posix, Host.Process, Host.Results, Host.Payloads,
  Host.Desktop, Host.Wayland, Host.Gtk, Host.Portal, Host.Suite;

begin
  try
    SetTextCodePage(Output, CP_UTF8);
    SetTextCodePage(ErrOutput, CP_UTF8);
    IgnoreSigPipe;
    if ParamStr(1).StartsWith('--') then
    begin
      Require((GetEnvironmentVariable('FIRELINUX_PRIVATE_TEST') = '1') and
        GetEnvironmentVariable('HOME').StartsWith('/tmp/firelinux-'), 'Helpers require a private test session');
      if ParamStr(1) = '--announce-x11' then
        AnnounceX11
      else if ParamStr(1) = '--portal' then
        RunPortal(StrToInt(ParamStr(2)))
      else if ParamStr(1) = '--gtk' then
        RunGtkPeer(ParamStr(2), ParamStr(3))
      else if ParamStr(1) = '--layout' then
        SwitchLayout
      else
        raise EArgumentException.Create('Unknown helper: ' + ParamStr(1));
    end
    else
      ExitCode := RunSuite;
  except
    on E: Exception do
    begin
      Writeln(ErrOutput, E.ClassName, ': ', E.Message);
      ExitCode := 1;
    end;
  end;
end.
