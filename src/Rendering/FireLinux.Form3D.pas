{ FireLinux: FMX 3D form presentation shared by X11 and Wayland. MIT license. }
unit FireLinux.Form3D;

interface

uses
  System.Types, FireLinux.Backend, FireLinux.Bitmaps, FireLinux.OpenGL, FireLinux.RasterFrame;

function DirectForm(const Info: TWindowBinding): Boolean;

procedure ReleaseFormSurface(const Info: TWindowBinding; const Readback: IGLReadback);

function PaintForm3D(Window: Pointer; const Info: TWindowBinding; Frame: PRasterFrame; const Dirty: TRectF; var Readback: IGLReadback): Boolean;

function CaptureForm3D(const Info: TWindowBinding; const Readback: IGLReadback): Pointer;

implementation

uses
  System.SysUtils, FMX.Types3D, FMX.Forms, FMX.Forms3D, FMX.Canvas.GPU,
  FMX.Context.Linux, FireLinux.Vulkan, FireLinux.Cairo;

function FormContext(const Info: TWindowBinding): TContext3D;
begin
  Result := nil;
  if Info.GPUSurface and (TObject(Info.Data) is TCustomForm3D) then
    Result := TCustomForm3D(Info.Data).Context
  else if Info.GPUSurface and (TObject(Info.Data) is TCustomForm) and
    (TCustomForm(Info.Data).Canvas is TCustomCanvasGpu) then
    Result := TCustomCanvasGpu(TCustomForm(Info.Data).Canvas).Context;
end;

procedure ReleaseFormSurface(const Info: TWindowBinding; const Readback: IGLReadback);
begin
  // The FMX context survives Hide, but its presentation objects belong to the old wl_surface.
  if Readback <> nil then
    Readback.ReleaseSurface;
  var Context := FormContext(Info);
  if Context is TVulkanContext then
    TVulkanContext(Context).ReleaseWindowSurface;
end;

function DirectForm(const Info: TWindowBinding): Boolean;
var
  C: TContext3D;
begin
  Result := False;
  if not Info.GPUSurface or Info.Popup or Info.Transparent then
    Exit;
  C := FormContext(Info);
  Result := ((C is TVulkanContext) or ((C is TCustomContextOpenGL) and CanPresentOpenGLWindow)) and
    (GetEnvironmentVariable('FIRELINUX_GPU_PRESENT') <> '0');
end;

function PaintForm3D(Window: Pointer; const Info: TWindowBinding; Frame: PRasterFrame; const Dirty: TRectF; var Readback: IGLReadback): Boolean;
var
  C: TContext3D;
  R: TRectF;
begin
  C := FormContext(Info);
  if C is TVulkanContext then
  begin
    if Dirty.IsEmpty and TVulkanContext(C).ResolveWindow(Frame) then
      Exit(True);
    R := Dirty;
    TVulkanContext(C).PaintWindow(Frame, R, TObject(Info.Data) is TCustomForm,
      procedure
      begin
        Info.Paint(Info.Data, Frame, R);
      end);
    Exit(True);
  end;
  Result := PaintOpenGLForm(Window, Info, Frame, Dirty, Readback);
end;

function CaptureForm3D(const Info: TWindowBinding; const Readback: IGLReadback): Pointer;
var
  C: TContext3D;
  W, H: Integer;
  B: PFmuxBitmap;
begin
  Result := nil;
  C := FormContext(Info);
  if (C is TCustomContextOpenGL) and (Readback <> nil) then
    Exit(Readback.Capture);
  if not (C is TVulkanContext) then
    Exit;
  W := TVulkanContext(C).PixelWidth;
  H := TVulkanContext(C).PixelHeight;
  if (W <= 0) or (H <= 0) or (Int64(W) * H > 67108864) then
    Exit;
  B := BitmapCreate(W, H, nil);
  try
    C.CopyToBits(B.Data, W * 4, Rect(0, 0, W, H));
    Result := B;
  except
    BitmapDestroy(B);
    raise;
  end;
end;

end.

