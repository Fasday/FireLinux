unit FireLinux.Bitmaps;

interface

type
  /// <summary>Contiguous premultiplied BGRA pixels shared by the software canvas and raster presentation.</summary>
  TFmuxBitmap = record
    Width, Height: Integer;
    Data: Pointer;
    OwnsData: Boolean;
  end;

  PFmuxBitmap = ^TFmuxBitmap;

function BitmapCreate(Width, Height: Integer; Bits: Pointer): Pointer; cdecl;
procedure BitmapDestroy(Bitmap: Pointer); cdecl;
procedure GetBitmapInfo(Bitmap: Pointer; var Width, Height: Integer; var Data: Pointer); cdecl;

implementation

uses System.SysUtils;

function BitmapCreate(Width, Height: Integer; Bits: Pointer): Pointer; cdecl;
var
  B: PFmuxBitmap;
begin
  if (Width < 0) or (Height < 0) or (Int64(Width) * Height > High(NativeInt) div 4) then
    raise EArgumentOutOfRangeException.Create('Invalid bitmap dimensions');
  New(B);
  try
    B.Width := Width;
    B.Height := Height;
    B.OwnsData := Bits = nil;
    if B.OwnsData then
      B.Data := AllocMem(NativeInt(Width) * Height * 4)
    else
      B.Data := Bits;
    Result := B;
  except
    Dispose(B);
    raise;
  end;
end;

procedure BitmapDestroy(Bitmap: Pointer); cdecl;
var
  B: PFmuxBitmap;
begin
  B := Bitmap;
  if B = nil then
    Exit;
  if B.OwnsData then
    FreeMem(B.Data);
  Dispose(B);
end;

procedure GetBitmapInfo(Bitmap: Pointer; var Width, Height: Integer; var Data: Pointer); cdecl;
var
  B: PFmuxBitmap;
begin
  B := Bitmap;
  if B = nil then
  begin
    Width := 0;
    Height := 0;
    Data := nil;
    Exit;
  end;
  Width := B.Width;
  Height := B.Height;
  Data := B.Data;
end;

end.
