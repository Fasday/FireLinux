unit FireLinux.Display;

interface

procedure RegisterDisplayServices;

implementation

uses
  System.Types, System.SysUtils, System.UITypes, System.Devices, System.Math,
  FMX.Platform, FMX.Forms, FMX.Types, FMX.Platform.Linux, FireLinux.Backend;

type
  TDisplayService = class(TInterfacedObject, IFMXScreenService, IFMXMultiDisplayService,
    IFMXDeviceMetricsService, IFMXMouseService, IFMXCursorService)
  private
    FCursor: TCursor;
    FDisplays: TArray<TDisplay>;
  public
    procedure UpdateDisplayInformation;
    function GetDisplayCount: Integer;
    function GetDisplay(const Index: Integer): TDisplay;
    function DisplayFromWindow(const Handle: TWindowHandle): TDisplay;
    function DisplayFromPoint(const Handle: TWindowHandle; const Point: TPoint): TDisplay;
    function GetDesktopRect: TRectF;
    function GetWorkAreaRect: TRectF;
    function GetPhysicalDesktopRect: TRect;
    function GetPhysicalWorkAreaRect: TRect;
    function GetDesktopCenterRect(const Size: TSizeF): TRectF;
    function GetDisplayMetrics: TDeviceDisplayMetrics;
    function GetScreenScale: Single;
    function GetScreenSize: TPointF;
    function GetScreenOrientation: TScreenOrientation;
    procedure SetSupportedScreenOrientations(const Orientations: TScreenOrientations);
    function GetMousePos: TPointF;
    procedure SetCursor(const Value: TCursor);
    function GetCursor: TCursor;
  end;

function Physical(const Bounds: TRectF; Scale: Single): TRect;
begin
  Result := Rect(Round(Bounds.Left * Scale), Round(Bounds.Top * Scale),
    Round(Bounds.Right * Scale), Round(Bounds.Bottom * Scale));
end;

procedure TDisplayService.UpdateDisplayInformation;
var
  Info: TOutputInfo;
  Displays: TArray<TDisplay>;
begin
  SetLength(Displays, Driver.GetDisplayInfo(nil, 0));
  for var I := 0 to High(Displays) do
  begin
    Info := Default(TOutputInfo);
    Driver.GetDisplayInfo(@Info, I);
    var D := TDisplay.Create(I, Info.Primary, TRectF.Create(Info.BoundsRect), TRectF.Create(Info.WorkareaRect));
    D.Id := I;
    D.Scale := Info.Scale;
    D.PhysicalBounds := Info.PhysicalBounds;
    if D.PhysicalBounds.IsEmpty then
      D.PhysicalBounds := Physical(D.Bounds, D.Scale);
    var Local := D.Workarea;
    Local.Offset(-D.Bounds.Left, -D.Bounds.Top);
    D.PhysicalWorkarea := Physical(Local, D.Scale);
    D.PhysicalWorkarea.Offset(D.PhysicalBounds.Left, D.PhysicalBounds.Top);
    Displays[I] := D;
  end;
  FDisplays := Displays;
end;

function TDisplayService.GetDisplayCount: Integer;
begin
  Result := Length(FDisplays);
end;

function TDisplayService.GetDisplay(const Index: Integer): TDisplay;
begin
  if not InRange(Index, 0, High(FDisplays)) then
    raise EArgumentOutOfRangeException.CreateFmt('Invalid display index %d', [Index]);
  Result := FDisplays[Index];
end;

function TDisplayService.DisplayFromWindow(const Handle: TWindowHandle): TDisplay;
begin
  if Handle is TLinuxWindowHandle then
    Exit(GetDisplay(Driver.GetDisplayFromWindow(TLinuxWindowHandle(Handle).Window)));
  Result := GetDisplay(0);
end;

function TDisplayService.DisplayFromPoint(const Handle: TWindowHandle; const Point: TPoint): TDisplay;
begin
  Result := GetDisplay(Driver.GetDisplayFromPoint(Point));
end;

function TDisplayService.GetDesktopRect: TRectF;
begin
  Result := GetDisplay(0).Bounds;
  for var I := 1 to High(FDisplays) do
    Result := TRectF.Union(Result, FDisplays[I].Bounds);
end;

function TDisplayService.GetPhysicalDesktopRect: TRect;
begin
  Result := GetDisplay(0).PhysicalBounds;
  for var I := 1 to High(FDisplays) do
    Result := TRect.Union(Result, FDisplays[I].PhysicalBounds);
end;

function TDisplayService.GetWorkAreaRect: TRectF;
begin
  Result := GetDisplay(0).Workarea;
end;

function TDisplayService.GetPhysicalWorkAreaRect: TRect;
begin
  Result := GetDisplay(0).PhysicalWorkarea;
end;

function TDisplayService.GetDesktopCenterRect(const Size: TSizeF): TRectF;
begin
  var Center := GetWorkAreaRect.CenterPoint;
  Result := TRectF.Create(PointF(Center.X - Size.Width / 2, Center.Y - Size.Height / 2), Size.Width, Size.Height);
end;

function TDisplayService.GetDisplayMetrics: TDeviceDisplayMetrics;
begin
  var Display := GetDisplay(0);
  var Size := Display.Bounds.Round.Size;
  Result := TDeviceDisplayMetrics.Create(Display.PhysicalBounds.Size, Size, Size.Width / Max(1, Size.Height),
    Round(96 * Display.Scale), Display.Scale, 1);
end;

function TDisplayService.GetScreenSize: TPointF;
begin
  Result := Driver.GetScreenSize;
end;

function TDisplayService.GetScreenScale: Single;
begin
  Result := Driver.GetScreenScale;
end;

function TDisplayService.GetScreenOrientation: TScreenOrientation;
begin
  var Size := GetScreenSize;
  if Size.Y > Size.X then
    Exit(TScreenOrientation.Portrait);
  Result := TScreenOrientation.Landscape;
end;

procedure TDisplayService.SetSupportedScreenOrientations(const Orientations: TScreenOrientations);
begin
  // Output rotation is controlled by the desktop.
end;

function TDisplayService.GetMousePos: TPointF;
begin
  Result := Driver.GetMousePos;
end;

procedure TDisplayService.SetCursor(const Value: TCursor);
begin
  FCursor := Value;
  Driver.SetCursor(Value);
end;

function TDisplayService.GetCursor: TCursor;
begin
  Result := FCursor;
end;

procedure RegisterDisplayServices;
begin
  var Services := TPlatformServices.Current;
  var Display := TDisplayService.Create;
  Services.AddPlatformService(IFMXScreenService, Display);
  Services.AddPlatformService(IFMXMultiDisplayService, Display);
  Services.AddPlatformService(IFMXDeviceMetricsService, Display);
  Services.AddPlatformService(IFMXMouseService, Display);
  Services.AddPlatformService(IFMXCursorService, Display);
  Display.UpdateDisplayInformation;
  var Metrics := Display.GetDisplayMetrics;
  TDeviceInfo.ThisDevice := TDeviceInfo.AddDevice(TDeviceInfo.TDeviceClass.Desktop, 'Linux',
    Metrics.PhysicalScreenSize, Metrics.LogicalScreenSize, TOSVersion.Platform, Metrics.PixelsPerInch);
end;

end.
