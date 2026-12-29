unit Host.Payloads;

interface

uses System.SysUtils;

const
  TextMime = 'text/plain;charset=utf-8';
  UriMime = 'text/uri-list';
  FileUris = 'file:///tmp/%E6%BC%A2%20%E5%AD%97%F0%9F%98%80.txt'#13#10'file:///tmp/a%23b%25.png'#13#10;
  DragPrefix = 'Привет 你好 😀';

function DragText: UTF8String;
function ReadPixels(const Path: string; Width, Height: Integer): TBytes;
function SamplePng: TBytes;
procedure CheckPng(const Path: string);

implementation

uses System.IOUtils, FireLinux.CairoApi, Host.Process;

const
  Sample: array[0..15] of Byte = ($12,$34,$56,$FF, 0,$FF,0,$FF, $76,$54,$32,$FF, $FF,0,0,$FF);

function DragText: UTF8String;
begin
  Result := UTF8String(DragPrefix + StringOfChar('x', 1024 * 1024));
end;

function ReadPixels(const Path: string; Width, Height: Integer): TBytes;
begin
  LoadGraphicsLibraries;
  var Data := TFile.ReadAllBytes(Path);
  var Loader := gdk_pixbuf_loader_new();
  Require(Loader <> nil, 'Cannot create PNG loader');
  try
    var Loaded := gdk_pixbuf_loader_write(Loader, Pointer(Data), Length(Data), nil);
    Require((gdk_pixbuf_loader_close(Loader, nil) <> 0) and (Loaded <> 0), 'Cannot decode ' + Path);
    var Image := gdk_pixbuf_loader_get_pixbuf(Loader);
    Require((Image <> nil) and (gdk_pixbuf_get_n_channels(Image) = 4), 'Expected RGBA image');
    Require((gdk_pixbuf_get_width(Image) = Width) and (gdk_pixbuf_get_height(Image) = Height), 'PNG dimensions');
    var Row := Width * 4;
    SetLength(Result, Row * Height);
    for var Y := 0 to Height - 1 do
      Move((gdk_pixbuf_get_pixels(Image) + Y * gdk_pixbuf_get_rowstride(Image))^, Result[Y * Row], Row);
  finally
    g_object_unref(Loader);
  end;
end;

function SamplePng: TBytes;
var
  Buffer: Pointer;
  Size: NativeUInt;
begin
  LoadGraphicsLibraries;
  var Image := gdk_pixbuf_new(0, 1, 8, 2, 2);
  Require(Image <> nil, 'Cannot allocate sample');
  Buffer := nil;
  try
    Move(Sample, gdk_pixbuf_get_pixels(Image)^, SizeOf(Sample));
    Require(gdk_pixbuf_save_to_bufferv(Image, @Buffer, @Size, 'png', nil, nil, nil) <> 0, 'PNG encoding');
    SetLength(Result, Size);
    Move(Buffer^, Result[0], Size);
  finally
    g_free(Buffer);
    g_object_unref(Image);
  end;
end;

procedure CheckPng(const Path: string);
begin
  var Pixels := ReadPixels(Path, 2, 2);
  Require((Length(Pixels) = SizeOf(Sample)) and CompareMem(Pointer(Pixels), @Sample, SizeOf(Sample)), 'PNG pixels');
end;

end.
