unit FireLinux.Backend.Factory;

interface

procedure OpenDisplay;

implementation

uses
  System.SysUtils, FireLinux.Backend, FireLinux.Log, FireLinux.Fmux,
  FireLinux.Wayland.Fmux, FireLinux.X11.Fmux;

procedure OpenDisplay;
var
  Mode: string;
begin
  Mode := GetEnvironmentVariable('FIRELINUX_BACKEND').Trim.ToLower;
  try
    if (Mode <> '') and (Mode <> 'auto') and (Mode <> 'x11') and (Mode <> 'wayland') then
      raise EArgumentException.Create('FIRELINUX_BACKEND must be auto, wayland or x11');
    AssignSharedFmuxApi;
    // Connect only once: an inherited WAYLAND_SOCKET is a single-use descriptor.
    if (Mode = 'wayland') or ((Mode <> 'x11') and ((GetEnvironmentVariable('WAYLAND_SOCKET') <> '') or
      (GetEnvironmentVariable('XDG_RUNTIME_DIR') <> '') or GetEnvironmentVariable('WAYLAND_DISPLAY').StartsWith('/'))) then
    begin
      AssignWaylandApi;
      try
        Driver.ConnectDisplay;
        Exit;
      except
        on E: EWaylandConnectionError do
        begin
          if Mode = 'wayland' then
            raise;
          WlLog(TWlLogLevel.Warning, 'Wayland unavailable: %s; trying X11', [E.Message]);
        end;
      end;
    end;
    AssignX11Api;
    Driver.ConnectDisplay;
  except
    on E: Exception do
    begin
      // FMX has no application exception handler during platform registration.
      WlLog(TWlLogLevel.Error, E.Message);
      Halt(1);
    end;
  end;
end;

end.
