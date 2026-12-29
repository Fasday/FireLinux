unit FireLinux.Platform;

interface

procedure RegisterApplicationServices;

implementation

uses
  System.Classes, System.SysUtils, System.Types, System.UITypes, FMX.Types, FMX.Forms,
  FMX.Platform, FireLinux.Backend, FireLinux.Log, FireLinux.Posix, FireLinux.Fmux;

type
  TApplicationAccess = class(TApplication);
  TApplicationService = class(TInterfacedObject, IFMXApplicationService, IFMXTimerService,
    IFMXLoggingService, IFMXSystemInformationService, IFMXListingService, IFMXDefaultMetricsService)
  private
    FRunning, FStopping: Boolean;
    FTitle: string;
    procedure NotifyMainThread(Sender: TObject);
  public
    procedure Run;
    procedure Terminate;
    function Running: Boolean;
    function Terminating: Boolean;
    function HandleMessage: Boolean;
    procedure WaitMessage;
    function GetDefaultTitle: string;
    function GetTitle: string;
    procedure SetTitle(const Value: string);
    function GetVersionString: string;
    function CreateTimer(Interval: Integer; TimerFunc: TTimerProc): TFmxHandle;
    function DestroyTimer(Timer: TFmxHandle): Boolean;
    function GetTick: Double;
    procedure Log(const Format: string; const Args: array of const);
    function GetScrollingBehaviour: TScrollingBehaviours;
    function GetMinScrollThumbSize: Single;
    function GetCaretWidth: Integer;
    function GetMenuShowDelay: Integer;
    function GetHeaderBehaviors: TListingHeaderBehaviors;
    function GetSearchFeatures: TListingSearchFeatures;
    function GetTransitionFeatures: TListingTransitionFeatures;
    function GetEditModeFeatures: TListingEditModeFeatures;
    function SupportsDefaultSize(const Component: TComponentKind): Boolean;
    function GetDefaultSize(const Component: TComponentKind): TSize;
  end;

procedure SynchronizeThreads;
begin
  CheckSynchronize;
end;

procedure TApplicationService.NotifyMainThread(Sender: TObject);
begin
  Driver.Wake(SynchronizeThreads);
end;

procedure Idle;
var
  Done: Boolean;
begin
  // The driver waits for input after idle, including inside nested modal loops.
  TApplicationAccess(Application).DoIdle(Done);
  if CheckSynchronize or not Done then
    Driver.Wake(SynchronizeThreads);
end;

procedure TApplicationService.Run;
begin
  if FRunning or FStopping then
    Exit;
  FRunning := True;
  try
    Application.RealCreateForms;
    while not FStopping do
    try
      Driver.RunLoop(Idle);
      Break;
    except
      Application.HandleException(Self);
    end;
  finally
    FRunning := False;
  end;
end;

procedure TApplicationService.Terminate;
begin
  FStopping := True;
  Application.Terminated := True;
  Driver.StopLoop;
end;

function TApplicationService.Running: Boolean;
begin
  Result := FRunning;
end;

function TApplicationService.Terminating: Boolean;
begin
  Result := FStopping;
end;

function TApplicationService.HandleMessage: Boolean;
begin
  Result := not FStopping and Driver.Pump(0);
end;

procedure TApplicationService.WaitMessage;
begin
  if not FStopping then
    Driver.Pump(10);
end;

function TApplicationService.GetDefaultTitle: string;
begin
  Result := ChangeFileExt(ExtractFileName(ParamStr(0)), '');
end;

function TApplicationService.GetTitle: string;
begin
  Result := FTitle;
  if Result = '' then
    Result := GetDefaultTitle;
end;

procedure TApplicationService.SetTitle(const Value: string);
begin
  FTitle := Value;
end;

function TApplicationService.GetVersionString: string;
begin
  Result := ApplicationVersion;
end;

procedure DispatchTimer(Data, Code: Pointer);
var
  Callback: TTimerProc;
begin
  TMethod(Callback).Data := Data;
  TMethod(Callback).Code := Code;
  try
    Callback;
  except
    Application.HandleException(nil);
  end;
end;

function TApplicationService.CreateTimer(Interval: Integer; TimerFunc: TTimerProc): TFmxHandle;
begin
  if not Assigned(TimerFunc) then
    Exit(0);
  Result := Driver.AddTimer(Interval, DispatchTimer, TMethod(TimerFunc).Data, TMethod(TimerFunc).Code);
end;

function TApplicationService.DestroyTimer(Timer: TFmxHandle): Boolean;
begin
  Result := Driver.RemoveTimer(Timer);
end;

function TApplicationService.GetTick: Double;
begin
  Result := MonotonicMs / 1000;
end;

procedure TApplicationService.Log(const Format: string; const Args: array of const);
begin
  WlLog(TWlLogLevel.Debug, Format, Args);
end;

function TApplicationService.GetScrollingBehaviour: TScrollingBehaviours;
begin
  Result := [TScrollingBehaviour.Animation];
end;

function TApplicationService.GetMinScrollThumbSize: Single;
begin
  Result := 16;
end;

function TApplicationService.GetCaretWidth: Integer;
begin
  Result := 1;
end;

function TApplicationService.GetMenuShowDelay: Integer;
begin
  Result := 250;
end;

function TApplicationService.GetHeaderBehaviors: TListingHeaderBehaviors;
begin
  Result := [];
end;

function TApplicationService.GetSearchFeatures: TListingSearchFeatures;
begin
  Result := [TListingSearchFeature.StayOnTop];
end;

function TApplicationService.GetTransitionFeatures: TListingTransitionFeatures;
begin
  Result := [TListingTransitionFeature.EditMode];
end;

function TApplicationService.GetEditModeFeatures: TListingEditModeFeatures;
begin
  Result := [TListingEditModeFeature.Delete];
end;

function TApplicationService.SupportsDefaultSize(const Component: TComponentKind): Boolean;
begin
  Result := Component in [TComponentKind.Button, TComponentKind.Edit, TComponentKind.ScrollBar];
end;

function TApplicationService.GetDefaultSize(const Component: TComponentKind): TSize;
begin
  case Component of
    TComponentKind.Button:
      Result := TSize.Create(80, 24);
    TComponentKind.Edit:
      Result := TSize.Create(100, 24);
    TComponentKind.ScrollBar:
      Result := TSize.Create(16, 16);
  else
    Result := TSize.Create(0, 0);
  end;
end;

procedure ReleaseApplication;
begin
  // FMX.Forms adds its form cleanup later, so it runs before this exit procedure.
  Application.Free;
  Application := nil;
end;

procedure RegisterApplicationServices;
begin
  var Services := TPlatformServices.Current;
  var App := TApplicationService.Create;
  Services.AddPlatformService(IFMXApplicationService, App);
  Services.AddPlatformService(IFMXLoggingService, App);
  Services.AddPlatformService(IFMXTimerService, App);
  Services.AddPlatformService(IFMXSystemInformationService, App);
  Services.AddPlatformService(IFMXListingService, App);
  Services.AddPlatformService(IFMXDefaultMetricsService, App);
  Application := TApplication.Create(nil);
  AddExitProc(ReleaseApplication);
  System.Classes.WakeMainThread := App.NotifyMainThread;
end;

end.
