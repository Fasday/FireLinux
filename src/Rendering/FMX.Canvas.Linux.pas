{ FireLinux CPU canvas. Window contexts are borrowed for one paint; bitmaps own their pixels. }
unit FMX.Canvas.Linux;

interface

uses
  System.Classes, System.Types, System.UITypes, System.Math.Vectors,
  FMX.Types, FMX.Graphics, FMX.TextLayout;

type
  TLinuxCanvas = class(TCanvas)
  private
    FContext: Pointer;
    FDocument: Pointer;
    function Source(const Brush: TBrush; const Bounds: TRectF; Opacity: Single): Boolean;
    procedure Outline(const Brush: TStrokeBrush; const Bounds: TRectF; Opacity: Single);
  protected
    class function DoInitializeBitmap(const Width, Height: Integer; const Scale: Single; var PixelFormat: TPixelFormat): THandle; override;
    class procedure DoFinalizeBitmap(var Bitmap: THandle); override;
    class function DoMapBitmap(const Bitmap: THandle; const Access: TMapAccess; var Data: TBitmapData): Boolean; override;
    class procedure DoUnmapBitmap(const Bitmap: THandle; var Data: TBitmapData); override;
    function CreateSaveState: TCanvasSaveState; override;
    function DoBeginScene(Clips: PClipRects; Context: THandle): Boolean; override;
    procedure DoEndScene; override;
    procedure DoSetMatrix(const M: TMatrix); override;
    procedure DoIntersectClipRect(const R: TRectF); override;
    procedure DoExcludeClipRect(const R: TRectF); override;
    procedure DoClear(const Color: TAlphaColor); override;
    procedure DoClearRect(const R: TRectF; const Color: TAlphaColor); override;
    procedure DoDrawBitmap(const Image: TBitmap; const Src, Dest: TRectF; const Opacity: Single; const Fast: Boolean); override;
    procedure DoDrawLine(const A, B: TPointF; const Opacity: Single; const Brush: TStrokeBrush); override;
    procedure DoDrawRect(const R: TRectF; const Opacity: Single; const Brush: TStrokeBrush); override;
    procedure DoDrawEllipse(const R: TRectF; const Opacity: Single; const Brush: TStrokeBrush); override;
    procedure DoDrawPath(const Shape: TPathData; const Opacity: Single; const Brush: TStrokeBrush); override;
    procedure DoFillRect(const R: TRectF; const Opacity: Single; const Brush: TBrush); override;
    procedure DoFillEllipse(const R: TRectF; const Opacity: Single; const Brush: TBrush); override;
    procedure DoFillPath(const Shape: TPathData; const Opacity: Single; const Brush: TBrush); override;
  public
    constructor CreatePDF(var Output: TStream; const WidthPoints, HeightPoints: Single);
    destructor Destroy; override;
    procedure NewPage;
    class function GetCanvasStyle: TCanvasStyles; override;
    function PtInPath(const Point: TPointF; const Shape: TPathData): Boolean; override;
  end;

  TLinuxTextLayout = class(TTextLayout)
  private
    FLayout: Pointer;
    FBounds: TRectF;
    function Origin: TPointF;
  protected
    property Layout: Pointer read FLayout;
    procedure DoRenderLayout; override;
    procedure DoDrawLayout(const Canvas: TCanvas); override;
    function DoPositionAtPoint(const Point: TPointF): Integer; override;
    function DoRegionForRange(const Range: TTextRange): TRegion; override;
    function GetTextRect: TRectF; override;
    function GetTextHeight: Single; override;
    function GetTextWidth: Single; override;
  public
    destructor Destroy; override;
    procedure ConvertToPath(const Path: TPathData); override;
  end;

function CreateBitmapFromHandle(Handle: Pointer): TBitmap;
function TakeScreenshot: TBitmap;
procedure RegisterLinuxCanvas;
procedure UnregisterLinuxCanvas;

implementation

uses
  System.Math, System.SysUtils, System.UIConsts, System.Generics.Collections,
  FMX.Canvas.GPU, FMX.Types3D, FireLinux.Vulkan, FireLinux.VulkanCanvas,
  FireLinux.Bitmaps, FireLinux.Backend, FireLinux.Cairo, FireLinux.BitmapCodec;

type
  TCairoSave = class(TCanvasSaveState)
  protected
    procedure AssignTo(Dest: TPersistent); override;
  public
    procedure Assign(Source: TPersistent); override;
  end;

procedure TCairoSave.Assign(Source: TPersistent);
begin
  inherited;
  Save(TLinuxCanvas(Source).FContext);
end;

procedure TCairoSave.AssignTo(Dest: TPersistent);
begin
  Restore(TLinuxCanvas(Dest).FContext);
  inherited;
end;

function TLinuxCanvas.CreateSaveState: TCanvasSaveState;
begin
  Result := TCairoSave.Create;
end;

class function TLinuxCanvas.GetCanvasStyle: TCanvasStyles;
begin
  Result := [TCanvasStyle.SupportClipRects];
end;

class function TLinuxCanvas.DoInitializeBitmap(const Width, Height: Integer; const Scale: Single; var PixelFormat: TPixelFormat): THandle;
begin
  PixelFormat := TPixelFormat.BGRA;
  Result := THandle(BitmapCreate(Width, Height, nil));
end;

class procedure TLinuxCanvas.DoFinalizeBitmap(var Bitmap: THandle);
begin
  BitmapDestroy(Pointer(Bitmap));
  Bitmap := 0;
end;

class function TLinuxCanvas.DoMapBitmap(const Bitmap: THandle; const Access: TMapAccess; var Data: TBitmapData): Boolean;
begin
  var Pixels := PFmuxBitmap(Bitmap);
  Result := (Pixels <> nil) and (Pixels.Data <> nil);
  if Result then
  begin
    Data := TBitmapData.Create(Pixels.Width, Pixels.Height, TPixelFormat.BGRA);
    Data.Data := Pixels.Data;
    Data.Pitch := Pixels.Width * 4;
  end;
end;

class procedure TLinuxCanvas.DoUnmapBitmap(const Bitmap: THandle; var Data: TBitmapData);
begin
  Data.Data := nil;
end;

function WritePage(Output, Data: Pointer; Size: Cardinal): Boolean; cdecl;
begin
  TStream(Output).WriteBuffer(Data^, Size);
  Result := True;
end;

constructor TLinuxCanvas.CreatePDF(var Output: TStream; const WidthPoints, HeightPoints: Single);
begin
  inherited CreateFromWindow(nil, WidthPoints, HeightPoints, TCanvasQuality.HighQuality);
  if Output = nil then
    raise EArgumentNilException.Create('Output');
  FDocument := CreatePDFContext(Output, WritePage, WidthPoints, HeightPoints);
  if FDocument = nil then
    raise EWriteError.Create('Cannot create a PDF document');
end;

destructor TLinuxCanvas.Destroy;
begin
  if (FContext <> nil) and ((FDocument <> nil) or (Bitmap <> nil)) then
    DestroyCairoFrame(FContext);
  DestroyPDFContext(FDocument);
  inherited;
end;

procedure TLinuxCanvas.NewPage;
begin
  if not CairoPDFPage(FContext) then
    raise EWriteError.Create('Cannot finish the PDF page');
end;

function TLinuxCanvas.DoBeginScene(Clips: PClipRects; Context: THandle): Boolean;
begin
  if FDocument <> nil then
    FContext := CreateContext(FDocument)
  else if Bitmap <> nil then
    FContext := CreateContext(Pointer(Bitmap.Handle))
  else
    FContext := Pointer(Context);
  if not IsCairoContext(FContext) then
    Exit(False);
  Save(FContext);
  try
    Result := inherited DoBeginScene(Clips, Context);
    SetQuality(FContext, Ord(Quality));
    if (Clips <> nil) and (Length(Clips^) > 0) then
      SetClipRects(FContext, @Clips^[0], Length(Clips^));
  except
    DoEndScene;
    raise;
  end;
end;

procedure TLinuxCanvas.DoEndScene;
begin
  Restore(FContext);
  if (Bitmap <> nil) or (FDocument <> nil) then
    DestroyCairoFrame(FContext);
  FContext := nil;
  inherited;
end;

procedure TLinuxCanvas.DoSetMatrix(const M: TMatrix);
begin
  if FContext <> nil then
    FireLinux.Cairo.SetMatrix(FContext, M.m11, M.m12, M.m21, M.m22, M.m31, M.m32);
end;

procedure TLinuxCanvas.DoIntersectClipRect(const R: TRectF);
begin
  IntersectClip(FContext, R);
end;

procedure TLinuxCanvas.DoExcludeClipRect(const R: TRectF);
begin
  ExcludeClip(FContext, R);
end;

procedure TLinuxCanvas.DoClear(const Color: TAlphaColor);
begin
  FireLinux.Cairo.Clear(FContext, Color);
end;

procedure TLinuxCanvas.DoClearRect(const R: TRectF; const Color: TAlphaColor);
begin
  FireLinux.Cairo.ClearRect(FContext, R, Color);
end;

function TLinuxCanvas.Source(const Brush: TBrush; const Bounds: TRectF; Opacity: Single): Boolean;
  function At(const P: TPosition): TPointF;
  begin
    Result := PointF(Bounds.Left + Bounds.Width * P.X, Bounds.Top + Bounds.Height * P.Y);
  end;
begin
  if (Brush = nil) or (Opacity <= 0) then
    Exit(False);
  case Brush.Kind of
    TBrushKind.Resource:
      Exit(Source(Brush.Resource.Brush, Bounds, Opacity));
    TBrushKind.Solid:
      SetColor(FContext, MakeColor(Brush.Color, Opacity));
    TBrushKind.Bitmap:
      begin
        if Brush.Bitmap.Bitmap.IsEmpty then
          Exit(False);
        SetBitmap(FContext, Pointer(Brush.Bitmap.Bitmap.Handle), Bounds, Ord(Brush.Bitmap.WrapMode));
      end;
    TBrushKind.Gradient:
      begin
        var G := Brush.Gradient;
        var Stops: TArray<TColorStop>;
        SetLength(Stops, G.Points.Count);
        for var I := 0 to High(Stops) do
        begin
          Stops[I].Color := G.Points[I].Color;
          Stops[I].Offset := G.Points[I].Offset;
        end;
        if G.Style = TGradientStyle.Linear then
          SetGradient(FContext, At(G.StartPosition), At(G.StopPosition), Pointer(Stops), Length(Stops))
        else
          SetRadialGradient(FContext, At(G.RadialTransform.RotationCenter), Bounds.TopLeft, Bounds.BottomRight,
            Pointer(Stops), Length(Stops));
      end;
  else
    Exit(False);
  end;
  Result := True;
end;

procedure TLinuxCanvas.Outline(const Brush: TStrokeBrush; const Bounds: TRectF; Opacity: Single);
begin
  if not Source(Brush, Bounds, Opacity) then
    Exit;
  SetStrokeWidth(FContext, Brush.Thickness);
  SetStrokeCap(FContext, Ord(Brush.Cap));
  SetStrokeJoin(FContext, Ord(Brush.Join));
  var Dashes := Brush.DashArray;
  SetStrokeDash(FContext, Brush.DashOffset, Pointer(Dashes), Length(Dashes));
  FireLinux.Cairo.Stroke(FContext, Opacity);
end;

procedure TLinuxCanvas.DoDrawBitmap(const Image: TBitmap; const Src, Dest: TRectF; const Opacity: Single; const Fast: Boolean);
begin
  CairoDrawBitmap(FContext, Pointer(Image.Handle), Src, Dest, Opacity, Fast);
end;

procedure TLinuxCanvas.DoDrawLine(const A, B: TPointF; const Opacity: Single; const Brush: TStrokeBrush);
begin
  LinePath(FContext, A, B);
  Outline(Brush, TRectF.Create(A, B, True), Opacity);
end;

procedure TLinuxCanvas.DoDrawRect(const R: TRectF; const Opacity: Single; const Brush: TStrokeBrush);
begin
  RectPath(FContext, R);
  Outline(Brush, R, Opacity);
end;

procedure TLinuxCanvas.DoDrawEllipse(const R: TRectF; const Opacity: Single; const Brush: TStrokeBrush);
begin
  EllipsePath(FContext, R);
  Outline(Brush, R, Opacity);
end;

function PointsOf(const Shape: TPathData): TArray<TPathPoint>;
begin
  SetLength(Result, Shape.Count);
  for var I := 0 to High(Result) do
    Result[I] := Shape[I];
end;

procedure TLinuxCanvas.DoDrawPath(const Shape: TPathData; const Opacity: Single; const Brush: TStrokeBrush);
begin
  var Points := PointsOf(Shape);
  FireLinux.Cairo.Path(FContext, Pointer(Points), Length(Points));
  Outline(Brush, Shape.GetBounds, Opacity);
end;

function TLinuxCanvas.PtInPath(const Point: TPointF; const Shape: TPathData): Boolean;
begin
  var Points := PointsOf(Shape);
  Result := FireLinux.Cairo.PtInPath(Point, Pointer(Points), Length(Points));
end;

procedure TLinuxCanvas.DoFillRect(const R: TRectF; const Opacity: Single; const Brush: TBrush);
begin
  if Source(Brush, R, Opacity) then
  begin
    RectPath(FContext, R);
    FireLinux.Cairo.Fill(FContext, Opacity);
  end;
end;

procedure TLinuxCanvas.DoFillEllipse(const R: TRectF; const Opacity: Single; const Brush: TBrush);
begin
  if Source(Brush, R, Opacity) then
  begin
    EllipsePath(FContext, R);
    FireLinux.Cairo.Fill(FContext, Opacity);
  end;
end;

procedure TLinuxCanvas.DoFillPath(const Shape: TPathData; const Opacity: Single; const Brush: TBrush);
begin
  if Source(Brush, Shape.GetBounds, Opacity) then
  begin
    var Points := PointsOf(Shape);
    FireLinux.Cairo.Path(FContext, Pointer(Points), Length(Points));
    FireLinux.Cairo.Fill(FContext, Opacity);
  end;
end;

destructor TLinuxTextLayout.Destroy;
begin
  DestroyText(FLayout);
  inherited;
end;

procedure TLinuxTextLayout.DoRenderLayout;
begin
  DestroyText(FLayout);
  FLayout := nil;
  FLayout := CreateText(Self, MaxSize.X - Padding.Left - Padding.Right, MaxSize.Y - Padding.Top - Padding.Bottom);
  FireLinux.Cairo.GetTextRect(FLayout, FBounds);
end;

function TLinuxTextLayout.Origin: TPointF;
begin
  Result := TopLeft + PointF(Padding.Left, Padding.Top);
  if not WordWrap and (Trimming = TTextTrimming.None) then
    case HorizontalAlign of
      TTextAlign.Center:
        Result.X := Result.X + (MaxSize.X - Width) / 2;
      TTextAlign.Trailing:
        Result.X := Result.X + MaxSize.X - Width;
    end;
  case VerticalAlign of
    TTextAlign.Center:
      Result.Y := Result.Y + (MaxSize.Y - Height) / 2;
    TTextAlign.Trailing:
      Result.Y := Result.Y + MaxSize.Y - Height;
  end;
end;

procedure TLinuxTextLayout.DoDrawLayout(const Canvas: TCanvas);
begin
  if (FLayout = nil) or (Opacity <= 0) then
    Exit;
  if Canvas is TCustomCanvasGpu then
  begin
    DrawGPUText(Canvas, FLayout, Origin, TopLeft, MaxSize, Color, Opacity);
    Exit;
  end;
  if not (Canvas is TLinuxCanvas) then
    Exit;
  var Context := TLinuxCanvas(Canvas).FContext;
  if Context = nil then
    Exit;
  var P := Origin;
  Save(Context);
  try
    IntersectClip(Context, TRectF.Create(TopLeft, MaxSize.X, MaxSize.Y));
    // Pango can change the source color for individual runs. Apply opacity to
    // the whole group only for attributed text.
    if AttributesCount > 0 then
    begin
      FireLinux.Cairo.SetColor(Context, Color);
      DrawText(Context, FLayout, P.X, P.Y, Opacity);
    end
    else
    begin
      FireLinux.Cairo.SetColor(Context, MakeColor(Color, Opacity));
      DrawText(Context, FLayout, P.X, P.Y, 1);
    end;
  finally
    Restore(Context);
  end;
end;

function TLinuxTextLayout.GetTextRect: TRectF;
begin
  Result := FBounds;
  Result.Offset(Origin);
end;

function TLinuxTextLayout.GetTextHeight: Single;
begin
  Result := FBounds.Height;
end;

function TLinuxTextLayout.GetTextWidth: Single;
begin
  Result := FBounds.Width;
end;

function TLinuxTextLayout.DoPositionAtPoint(const Point: TPointF): Integer;
begin
  var Local := Point - Origin;
  Result := FireLinux.Cairo.PositionAtPoint(FLayout, @Local);
end;

function TLinuxTextLayout.DoRegionForRange(const Range: TTextRange): TRegion;
begin
  if (Range.Pos < 0) or (Range.Pos > Length(Text)) or (Range.Length < 0) or (FLayout = nil) then
    Exit(nil);
  var Count := Min(Range.Length, Length(Text) - Range.Pos);
  SetLength(Result, Max(1, Count));
  SetLength(Result, MeasureRange(FLayout, Range.Pos, Count, @Result[0]));
  var Offset := Origin;
  for var I := 0 to High(Result) do
    Result[I].Offset(Offset);
end;

procedure TLinuxTextLayout.ConvertToPath(const Path: TPathData);
begin
  var Points: TArray<TPathPoint>;
  SetLength(Points, TextToPath(FLayout, nil, 0));
  TextToPath(FLayout, Pointer(Points), Length(Points));
  var I := 0;
  while I < Length(Points) do
  begin
    case Points[I].Kind of
      TPathPointKind.MoveTo:
        Path.MoveTo(Points[I].Point);
      TPathPointKind.LineTo:
        Path.LineTo(Points[I].Point);
      TPathPointKind.CurveTo:
        begin
          Path.CurveTo(Points[I].Point, Points[I+1].Point, Points[I+2].Point);
          Inc(I, 2);
        end;
      TPathPointKind.Close:
        Path.ClosePath;
    end;
    Inc(I);
  end;
end;

function CreateBitmapFromHandle(Handle: Pointer): TBitmap;
var
  Data: TBitmapData;
begin
  var Source := PFmuxBitmap(Handle);
  if Source = nil then
    Exit(nil);
  Result := TBitmap.Create(Source.Width, Source.Height);
  try
    if Result.Map(TMapAccess.Write, Data) then
    try
      for var Y := 0 to Source.Height - 1 do
        Move((PByte(Source.Data) + Y * Source.Width * 4)^, (PByte(Data.Data) + Y * Data.Pitch)^, Source.Width * 4);
    finally
      Result.Unmap(Data);
    end;
  except
    Result.Free;
    raise;
  end;
end;

function TakeScreenshot: TBitmap;
begin
  var Frame := Driver.TakeScreenshot;
  try
    Result := CreateBitmapFromHandle(Frame);
  finally
    BitmapDestroy(Frame);
  end;
end;

var
  HasGPUCanvas: Boolean;

procedure RegisterLinuxCanvas;
begin
  TCanvasManager.RegisterCanvas(TLinuxCanvas, True, True);
  TTextLayoutManager.RegisterTextLayout(TLinuxTextLayout, TLinuxCanvas);
  if SameText(GetEnvironmentVariable('FIRELINUX_CANVAS').Trim, 'vulkan') and
    (TContextManager.DefaultContextClass = TVulkanContext) then
  begin
    RegisterVulkanCanvas;
    HasGPUCanvas := True;
    TTextLayoutManager.RegisterTextLayout(TLinuxTextLayout, TCanvasManager.DefaultCanvas);
  end;
end;

procedure UnregisterLinuxCanvas;
begin
  if HasGPUCanvas then
    FMX.Canvas.GPU.UnregisterCanvasClasses;
  HasGPUCanvas := False;
end;

end.
