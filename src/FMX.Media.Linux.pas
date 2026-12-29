{ FireLinux camera devices. Playback has no registered codec on this platform. }
unit FMX.Media.Linux;

interface

uses FMX.Media;

type
  TLinuxCaptureDeviceManager = class(TCaptureDeviceManager)
  public
    constructor Create; override;
    destructor Destroy; override;
  end;

implementation

uses
  System.SysUtils, System.Classes, System.Types, System.Generics.Collections, FMX.Types, FMX.Graphics, FMX.Surfaces,
  FireLinux.Camera, FireLinux.Posix;

type
  TVideoDevice = class(TVideoCaptureDevice)
  private
    FCamera: Pointer;
    FProperties: array[TCaptureDevice.TProperty] of string;
    FFrame: TBitmapSurface;
    FActive: Boolean;
    procedure Publish(W, H: Integer; Pixels: Pointer);
  protected
    function GetDeviceProperty(const Prop: TCaptureDevice.TProperty): string; override;
    function GetDeviceState: TCaptureDeviceState; override;
    function GetCaptureSetting: TVideoCaptureSetting; override;
    function DoGetAvailableCaptureSettings: TArray<TVideoCaptureSetting>; override;
    function DoSetCaptureSetting(const Setting: TVideoCaptureSetting): Boolean; override;
    procedure DoStartCapture; override;
    procedure DoStopCapture; override;
    procedure DoSampleBufferToBitmap(const Bitmap: TBitmap; const Resize: Boolean); override;
  public
    destructor Destroy; override;
  end;

procedure AddCamera(Camera: Pointer; Identifier, Title, Description: PChar; IsDefault: Boolean; Context: Pointer); cdecl;
begin
  var Manager := TLinuxCaptureDeviceManager(Context);
  var Device := TVideoDevice.Create(Manager, IsDefault);
  Device.FCamera := Camera;
  Device.FProperties[TCaptureDevice.TProperty.UniqueID] := Identifier;
  Device.FProperties[TCaptureDevice.TProperty.Name] := Title;
  Device.FProperties[TCaptureDevice.TProperty.Description] := Description;
end;

constructor TLinuxCaptureDeviceManager.Create;
begin
  inherited;
  FireLinux.Camera.Enumerate(AddCamera, Self);
end;

destructor TLinuxCaptureDeviceManager.Destroy;
begin
  // Stop queued delivery while every device is still valid.
  for var I := 0 to Count - 1 do
    Devices[I].StopCapture;
  inherited;
end;

function TVideoDevice.GetDeviceProperty(const Prop: TCaptureDevice.TProperty): string;
begin
  Result := FProperties[Prop];
end;

function TVideoDevice.GetDeviceState: TCaptureDeviceState;
begin
  if FActive then
    Exit(TCaptureDeviceState.Capturing);
  Result := TCaptureDeviceState.Stopped;
end;

function TVideoDevice.GetCaptureSetting: TVideoCaptureSetting;
begin
  if FFrame <> nil then
    Exit(TVideoCaptureSetting.Create(FFrame.Width, FFrame.Height, 0));
  Result := TVideoCaptureSetting.Create;
end;

function TVideoDevice.DoGetAvailableCaptureSettings: TArray<TVideoCaptureSetting>;
begin
  Result := [GetCaptureSetting];
end;

function TVideoDevice.DoSetCaptureSetting(const Setting: TVideoCaptureSetting): Boolean;
begin
  // The driver negotiates a format when opening the device.
  Result := False;
end;

procedure TVideoDevice.Publish(W, H: Integer; Pixels: Pointer);
begin
  if FFrame = nil then
    FFrame := TBitmapSurface.Create;
  FFrame.SetSize(W, H, TPixelFormat.BGRA);
  for var Row := 0 to H - 1 do
    Move((PByte(Pixels) + Row * W * 4)^, FFrame.Scanline[Row]^, W * 4);
  SampleBufferReady(TMediaTime(MonotonicMs * (MediaTimeScale div 1000)));
end;

procedure Receive(Camera: Pointer; Width, Height: Integer; Pixels, Context: Pointer); cdecl;
begin
  TVideoDevice(Context).Publish(Width, Height, Pixels);
end;

procedure TVideoDevice.DoStartCapture;
begin
  if not FActive then
    FActive := FireLinux.Camera.StartCapture(FCamera, Receive, Self);
end;

procedure TVideoDevice.DoStopCapture;
begin
  if FActive then
    FireLinux.Camera.StopCapture(FCamera);
  FActive := False;
end;

procedure TVideoDevice.DoSampleBufferToBitmap(const Bitmap: TBitmap; const Resize: Boolean);
begin
  if (Bitmap = nil) or (FFrame = nil) then
    Exit;
  if Resize or ((Bitmap.Width = FFrame.Width) and (Bitmap.Height = FFrame.Height)) then
    Bitmap.Assign(FFrame)
  else if not Bitmap.IsEmpty then
  begin
    var Scaled := TBitmapSurface.Create;
    try
      Scaled.StretchFrom(FFrame, Bitmap.Width, Bitmap.Height, TPixelFormat.BGRA);
      Bitmap.Assign(Scaled);
    finally
      Scaled.Free;
    end;
  end;
end;

destructor TVideoDevice.Destroy;
begin
  DoStopCapture;
  FFrame.Free;
  inherited;
end;

end.
