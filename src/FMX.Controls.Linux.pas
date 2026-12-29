unit FMX.Controls.Linux;

interface

procedure InitControls;

implementation

uses
  System.SysUtils, FMX.Types, FMX.Controls, FMX.Styles, FMX.Platform.Linux, FireLinux.Input;

// Linked from the installed Linux SDK. No style resource is shipped by FireLinux.
{$R FMX.Controls.Linux.res}

type
  TWindowHint = class(THint)
  private
    [Weak] FOwner: TLinuxWindowHandle;
    procedure Refresh;
  protected
    procedure SetEnabled(const Value: Boolean); override;
  public
    constructor Create(const Handle: TWindowHandle); override;
    procedure SetHint(const Text: string); override;
    procedure SetPosition(const X, Y: Single); override;
  end;

constructor TWindowHint.Create(const Handle: TWindowHandle);
begin
  inherited;
  if Handle is TLinuxWindowHandle then
    FOwner := TLinuxWindowHandle(Handle);
end;

procedure TWindowHint.Refresh;
begin
  if FOwner = nil then
    Exit;
  if FEnabled then
    AddTooltip(FOwner.Window, PChar(GetShortText))
  else
    RemoveTooltip(FOwner.Window);
end;

procedure TWindowHint.SetEnabled(const Value: Boolean);
begin
  inherited;
  Refresh;
end;

procedure TWindowHint.SetHint(const Text: string);
begin
  inherited;
  Refresh;
end;

procedure TWindowHint.SetPosition(const X, Y: Single);
begin
  // The driver places hints next to the last pointer event in client coordinates.
end;

function DesktopStyle(const Platform: TOSPlatform): string;
begin
  Result := 'gnomestyle';
end;

procedure InitControls;
begin
  THint.RegisterClass(TWindowHint);
  TStyleManager.RegisterPlatformStyleResource(TOSPlatform.Linux, 'gnomestyle');
  TStyleManager.RegisterPlatformStyleResource(TOSPlatform.Linux, 'ubuntustyle');
  TStyleManager.RegisterPlatformStyleSelection(TOSPlatform.Linux, DesktopStyle);
end;

initialization
  InitControls;

end.
