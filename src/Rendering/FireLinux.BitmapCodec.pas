unit FireLinux.BitmapCodec;

interface

implementation

uses
  System.SysUtils, System.Classes, System.Types, System.Math, FMX.Types,
  FMX.Graphics, FMX.Surfaces, FireLinux.Cairo, FireLinux.Bitmaps;

type
  TPixbufCodec = class(TCustomBitmapCodec)
  public
    class function GetImageSize(const FileName: string): TPointF; override;
    class function IsValid(const Stream: TStream): Boolean; override;
    function LoadFromFile(const FileName: string; const Image: TBitmapSurface; const Limit: Cardinal = 0): Boolean; override;
    function LoadFromStream(const Stream: TStream; const Image: TBitmapSurface; const Limit: Cardinal = 0): Boolean; override;
    function LoadThumbnailFromFile(const FileName: string; const FitWidth, FitHeight: Single;
      const UseEmbedded: Boolean; const Image: TBitmapSurface): Boolean; override;
    function SaveToFile(const FileName: string; const Image: TBitmapSurface; const Params: PBitmapCodecSaveParams): Boolean; override;
    function SaveToStream(const Stream: TStream; const Image: TBitmapSurface; const Extension: string;
      const Params: PBitmapCodecSaveParams): Boolean; override;
  end;

function ReadData(Instance, Buffer: Pointer; Bytes: Cardinal): Integer; cdecl;
begin
  var Stream := TStream(Instance);
  if Buffer = nil then
    Exit(Min(Int64(MaxInt), Stream.Size - Stream.Position));
  Stream.ReadBuffer(Buffer^, Bytes);
  Result := 0;
end;

function WriteData(Instance, Buffer: Pointer; Bytes: Cardinal): Integer; cdecl;
begin
  TStream(Instance).WriteBuffer(Buffer^, Bytes);
  Result := 0;
end;

function Decode(const Stream: TStream; Image: TBitmapSurface; out Size: TPoint; Limit: Cardinal): Boolean;
var
  Bits: Pointer;
begin
  var Handle := LoadBitmap(ReadData, Stream, Size.X, Size.Y, Bits, 67108864);
  Result := Handle <> nil;
  if not Result then
    Exit;
  try
    if Image = nil then
      Exit;
    if (Limit > 0) and (Cardinal(Max(Size.X, Size.Y)) > Limit) then
      Exit(False);
    Image.SetSize(Size.X, Size.Y, TPixelFormat.BGRA);
    for var Y := 0 to Size.Y - 1 do
      Move((PByte(Bits) + Y * Size.X * 4)^, Image.Scanline[Y]^, Size.X * 4);
  finally
    BitmapDestroy(Handle);
  end;
end;

class function TPixbufCodec.GetImageSize(const FileName: string): TPointF;
var
  Size: TPoint;
begin
  var Stream := TFileStream.Create(FileName, fmOpenRead or fmShareDenyWrite);
  try
    if Decode(Stream, nil, Size, 0) then
      Exit(PointF(Size.X, Size.Y));
    Result := TPointF.Zero;
  finally
    Stream.Free;
  end;
end;

class function TPixbufCodec.IsValid(const Stream: TStream): Boolean;
var
  Size: TPoint;
begin
  var Pos := Stream.Position;
  try
    Result := Decode(Stream, nil, Size, 0);
  finally
    Stream.Position := Pos;
  end;
end;

function TPixbufCodec.LoadFromStream(const Stream: TStream; const Image: TBitmapSurface; const Limit: Cardinal): Boolean;
var
  Size: TPoint;
begin
  Result := Decode(Stream, Image, Size, Limit);
end;

function TPixbufCodec.LoadFromFile(const FileName: string; const Image: TBitmapSurface; const Limit: Cardinal): Boolean;
begin
  var Stream := TFileStream.Create(FileName, fmOpenRead or fmShareDenyWrite);
  try
    Result := LoadFromStream(Stream, Image, Limit);
  finally
    Stream.Free;
  end;
end;

function TPixbufCodec.LoadThumbnailFromFile(const FileName: string; const FitWidth, FitHeight: Single;
  const UseEmbedded: Boolean; const Image: TBitmapSurface): Boolean;
begin
  var Source := TBitmapSurface.Create;
  try
    Result := LoadFromFile(FileName, Source);
    if Result then
    begin
      var Ratio: Single := Min(1.0, Min(FitWidth / Source.Width, FitHeight / Source.Height));
      Image.StretchFrom(Source, Max(1, Round(Source.Width * Ratio)), Max(1, Round(Source.Height * Ratio)), TPixelFormat.BGRA);
    end;
  finally
    Source.Free;
  end;
end;

function TPixbufCodec.SaveToStream(const Stream: TStream; const Image: TBitmapSurface; const Extension: string;
  const Params: PBitmapCodecSaveParams): Boolean;
begin
  if (Image.PixelFormat = TPixelFormat.BGRA) and (Image.Pitch = Image.Width * 4) then
    Exit(BitmapSave(WriteData, Stream, Image.Width, Image.Height, Image.Bits, PChar(Extension)));
  var Converted := TBitmapSurface.Create;
  try
    Converted.StretchFrom(Image, Image.Width, Image.Height, TPixelFormat.BGRA);
    Result := BitmapSave(WriteData, Stream, Converted.Width, Converted.Height, Converted.Bits, PChar(Extension));
  finally
    Converted.Free;
  end;
end;

function TPixbufCodec.SaveToFile(const FileName: string; const Image: TBitmapSurface; const Params: PBitmapCodecSaveParams): Boolean;
begin
  var Stream := TFileStream.Create(FileName, fmCreate);
  try
    Result := SaveToStream(Stream, Image, ExtractFileExt(FileName), Params);
  finally
    Stream.Free;
  end;
end;

initialization
  TBitmapCodecManager.RegisterBitmapCodecClass('.png', 'PNG', True, TPixbufCodec);
  TBitmapCodecManager.RegisterBitmapCodecClass('.jpg', 'JPEG', True, TPixbufCodec);
  TBitmapCodecManager.RegisterBitmapCodecClass('.jpeg', 'JPEG', True, TPixbufCodec);
  TBitmapCodecManager.RegisterBitmapCodecClass('.bmp', 'Bitmap', True, TPixbufCodec);

end.
