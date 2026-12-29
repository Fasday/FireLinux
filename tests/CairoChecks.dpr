program CairoChecks;

uses
  System.StartUpCopy, System.SysUtils, System.Types, System.UITypes, System.Classes,
  FMX.Forms, FMX.Types, FMX.Graphics, FMX.TextLayout,
  FireLinux.Bitmaps, FireLinux.Cairo,
  CheckSupport, DUnitX.TestFramework, CheckRunner;

type
  [TestFixture]
  TCairoTests = class
  public
    [Test]
    procedure Raster;
    [TestCase('Normal', '100')]
    [TestCase('Fractional', '150')]
    [TestCase('HiDPI', '200')]
    procedure PartialRepaint(Percent: Integer);
    [Test]
    procedure UnicodeLayout;
    [TestCase('PNG', '.png')]
    [TestCase('JPEG', '.jpg')]
    procedure ImageCodec(const Extension: string);
  end;

function CodecRead(Param: Pointer; Bits: Pointer; Count: Cardinal): Integer; cdecl;
begin
  if Bits = nil then Exit(TStream(Param).Size);
  TStream(Param).ReadBuffer(Bits^, Count);
  Result := 0;
end;

function CodecWrite(Param: Pointer; Bits: Pointer; Count: Cardinal): Integer; cdecl;
begin
  TStream(Param).WriteBuffer(Bits^, Count);
  Result := 0;
end;

procedure TCairoTests.Raster;
var
  Bitmap: TBitmap;
  Data: TBitmapData;
  Pixel: Cardinal;
  Pixels: array[0..1023] of Cardinal;
  Context: Pointer;
begin
  Bitmap := TBitmap.Create(32, 32);
  try
    Assert.IsTrue(Bitmap.Canvas.ClassName = 'TLinuxCanvas', 'FMX uses Cairo canvas');
    Bitmap.Clear(0);
    Assert.IsTrue(Bitmap.Canvas.BeginScene, 'offscreen Cairo context');
    try
      Bitmap.Canvas.Fill.Color := $FFFF0000;
      Bitmap.Canvas.FillRect(RectF(0, 0, 16, 16), 0, 0, [], 0.5);
    finally
      Bitmap.Canvas.EndScene;
    end;
    Assert.IsTrue(Bitmap.Map(TMapAccess.Read, Data), 'map Cairo pixels');
    try
      Pixel := PCardinal(PByte(Data.GetScanline(8)) + 8 * 4)^;
      Assert.IsTrue((Pixel shr 24 >= 127) and (Pixel shr 24 <= 129), 'solid opacity applied once');
      Assert.IsTrue(((Pixel shr 16) and 255) = (Pixel shr 24), 'premultiplied BGRA');
    finally
      Bitmap.Unmap(Data);
    end;
  finally
    Bitmap.Free;
  end;

  FillChar(Pixels, SizeOf(Pixels), 0);
  Context := CreateCairoFrame(@Pixels[0], 32, 32, 32 * 4, 2);
  try
    SetMatrix(Context, 1, 0, 0, 1, 2, 2);
    SetColor(Context, $FFFFFFFF);
    RectPath(Context, RectF(0, 0, 4, 4));
    Fill(Context, 1);
  finally
    DestroyCairoFrame(Context);
  end;
  Assert.IsTrue(Pixels[5 * 32 + 5] = $FFFFFFFF, '2x transform and translation');
  Assert.IsTrue(Pixels[2 * 32 + 2] = 0, '2x transform leaves outside untouched');
  Context := CreateCairoFrame(@Pixels[0], 32, 32, 32 * 4, 2);
  try
    Save(Context);
    SetMatrix(Context, 1, 0, 0, 1, 0, 0);
    ExcludeClip(Context, RectF(4, 4, 6, 6));
    SetColor(Context, $FF0000FF);
    RectPath(Context, RectF(0, 0, 16, 16));
    Fill(Context, 1);
    Restore(Context);
  finally
    DestroyCairoFrame(Context);
  end;
  Assert.IsTrue(Pixels[9 * 32 + 9] = $FFFFFFFF, 'exclude clip at 2x');
  Assert.IsTrue(Pixels[20 * 32 + 20] = $FF0000FF, 'fill outside excluded clip');
end;

procedure TCairoTests.PartialRepaint(Percent: Integer);
const
  Width = 64;
  Height = 64;
  Background = $FFEEEEEE;
var
  Partial, Reference: array[0..Width * Height - 1] of Cardinal;
  Context: Pointer;
  Scale: Single;
  Previous, Current, Dirty: TRectF;
  Step, I: Integer;

  procedure DrawShape;
  begin
    SetColor(Context, $FF1177CC);
    RectPath(Context, Current);
    Fill(Context, 1);
  end;

begin
  Scale := Percent / 100;
  for I := 0 to High(Partial) do Partial[I] := Background;
  Previous := TRectF.Empty;
  for Step := 0 to 79 do
  begin
    Current := RectF(8.23 + Sin(Step * 0.3) * 3.5, 9.61 + Cos(Step * 0.2) * 2.75, 0, 0);
    Current.Right := Current.Left + 11.19;
    Current.Bottom := Current.Top + 8.43;
    if Step = 0 then Dirty := Current else Dirty := TRectF.Union(Previous, Current);
    Context := CreateCairoFrame(@Partial[0], Width, Height, Width * 4, Scale);
    try
      SetClipRects(Context, @Dirty, 1);
      ClearRect(Context, Dirty, Background);
      DrawShape;
    finally
      DestroyCairoFrame(Context);
    end;
    Context := CreateCairoFrame(@Reference[0], Width, Height, Width * 4, Scale);
    try
      Clear(Context, Background);
      DrawShape;
    finally
      DestroyCairoFrame(Context);
    end;
    Assert.IsTrue(CompareMem(@Partial[0], @Reference[0], SizeOf(Partial)),
      Format('Partial repaint differs from full frame at scale %.2f, step %d', [Scale, Step]));
    Previous := Current;
  end;
end;

procedure TCairoTests.UnicodeLayout;
var
  Layout: TTextLayout;
  Path: TPathData;
begin
  Layout := TTextLayoutManager.DefaultTextLayout.Create;
  Path := TPathData.Create;
  try
    Layout.BeginUpdate;
    Layout.Font.Family := 'sans';
    Layout.Font.Size := 18;
    Layout.HorizontalAlign := TTextAlign.Leading;
    Layout.VerticalAlign := TTextAlign.Leading;
    Layout.MaxSize := PointF(500, 100);
    Layout.Text := 'AéЖ😀Z';
    Layout.EndUpdate;
    Assert.IsTrue((Layout.TextWidth > 40) and (Layout.TextHeight > 10), 'Unicode text metrics');
    var Pair := Layout.RegionForRange(TTextRange.Create(3, 1));
    var Tail := Layout.RegionForRange(TTextRange.Create(4, 1));
    Assert.IsTrue((Length(Pair) = 1) and (Length(Tail) = 1) and (Pair[0] = Tail[0]), 'UTF-16 surrogate pair');
    var Last := Layout.RegionForRange(TTextRange.Create(5, 1));
    Assert.IsTrue((Length(Last) = 1) and (Layout.PositionAtPoint(PointF(Last[0].Left + 0.1, Last[0].CenterPoint.Y)) = 5),
      'UTF-8 hit test returns UTF-16 index');
    Layout.ConvertToPath(Path);
    Assert.IsTrue(Path.Count > 10, 'Text outlines');
    Layout.BeginUpdate;
    Layout.MaxSize := PointF(80, 200);
    Layout.WordWrap := True;
    Layout.Text := 'Перенос текста по словам';
    Layout.EndUpdate;
    Assert.IsTrue(Layout.TextHeight > 35, 'Cyrillic wrapping');
    var Caret := Layout.RegionForRange(TTextRange.Create(Length(Layout.Text), 0));
    Assert.IsTrue((Length(Caret) = 1) and (Caret[0].Top > 0) and (Caret[0].Width = 0), 'Caret on last visual line');
  finally
    Path.Free;
    Layout.Free;
  end;
end;

procedure TCairoTests.ImageCodec(const Extension: string);
var
  Pixels: array[0..3] of Cardinal;
  Stream: TMemoryStream;
  Bitmap, Bits: Pointer;
  W, H: Integer;
begin
  Pixels[0] := $FFFF0000; Pixels[1] := $80008000;
  Pixels[2] := $FF0000FF; Pixels[3] := 0;
  Stream := TMemoryStream.Create;
  try
    Assert.IsTrue(BitmapSave(CodecWrite, Stream, 2, 2, @Pixels[0], PChar(Extension)), Extension + ' encode');
    Stream.Position := 0;
    Bitmap := LoadBitmap(CodecRead, Stream, W, H, Bits, 1024);
    try
      Assert.IsTrue((Bitmap <> nil) and (W = 2) and (H = 2), Extension + ' decode');
      if Extension = '.png' then
        Assert.IsTrue(CompareMem(Bits, @Pixels[0], SizeOf(Pixels)), 'PNG alpha round trip');
    finally
      BitmapDestroy(Bitmap);
    end;
  finally
    Stream.Free;
  end;
end;

begin
  StartChecks;
  RunFixture(TCairoTests);
end.
