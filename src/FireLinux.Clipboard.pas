unit FireLinux.Clipboard;

interface

uses
  System.SysUtils;

const
  ClipboardMaxBytes = 16 * 1024 * 1024;
  ClipboardTextFormats: array[0..4] of string = ('text/plain;charset=utf-8', 'UTF8_STRING',
    'text/plain', 'TEXT', 'STRING');

type
  TClipboardItem = record
    Mime: string;
    Bytes: TBytes;
  end;

  TClipboardItems = TArray<TClipboardItem>;

  TClipboardFormats = function(const Candidates: array of string): TArray<string>;

  TClipboardRead = function(const Mime: string; out Bytes: TBytes): Boolean;

  TClipboardWrite = procedure(const Items: TClipboardItems);

function FindClipboardItem(const Items: TClipboardItems; const Mime: string): Integer;

procedure AssignClipboardApi(AvailableFormats: TClipboardFormats; ReadFormat: TClipboardRead; WriteFormats: TClipboardWrite);

function ReadClipboard(const Mime: string; out Bytes: TBytes): Boolean;
procedure WriteClipboard(const Mime: string; const Bytes: TBytes);
function HasText: Boolean;
function GetText: string;
procedure SetText(const Value: string);
function HasImage: Boolean;
function ReadImage(out Width, Height: Integer; out Pixels: TBytes): Boolean;
procedure SetImage(Data: Pointer; W, H: Integer);
function HasCustom(const Format: string): Boolean;

implementation

uses
  System.Classes, FireLinux.Api, FireLinux.Cairo;

const
  ImageFormats: array[0..7] of string = ('image/png', 'image/jpeg', 'image/bmp', 'image/x-bmp',
    'image/tiff', 'image/webp', 'image/gif', 'image/x-ms-bmp');
  MaxImagePixels = 16 * 1024 * 1024;

var
  GAvailableFormats: TClipboardFormats;
  GReadFormat: TClipboardRead;
  GWriteFormats: TClipboardWrite;

function FindClipboardItem(const Items: TClipboardItems; const Mime: string): Integer;
begin
  for Result := 0 to High(Items) do
    if Items[Result].Mime = Mime then
      Exit;
  Result := -1;
end;

procedure AddFormat(var Items: TClipboardItems; const Mime: string; const Bytes: TBytes);
var
  Index: Integer;
begin
  Index := FindClipboardItem(Items, Mime);
  if Index < 0 then
  begin
    Index := Length(Items);
    SetLength(Items, Index + 1);
    Items[Index].Mime := Mime;
  end;
  Items[Index].Bytes := Bytes;
end;

function LegacyText(const Mime: string): Boolean;
begin
  Result := (Mime = 'STRING') or (Mime = 'TEXT');
end;

function DecodeText(const Mime: string; const Bytes: TBytes): string;
var
  I: Integer;
begin
  if not LegacyText(Mime) then
    Exit(TEncoding.UTF8.GetString(Bytes));
  SetLength(Result, Length(Bytes));
  for I := 0 to High(Bytes) do
    Result[I + 1] := Char(Bytes[I]);
end;

function EncodeLegacyText(const Value: string): TBytes;
var
  I: Integer;
begin
  SetLength(Result, Length(Value));
  for I := 1 to Length(Value) do
    if Ord(Value[I]) <= 255 then
      Result[I - 1] := Ord(Value[I])
    else
      Result[I - 1] := Ord('?');
end;

procedure AddTextAliases(var Items: TClipboardItems);
var
  Mime, Alias: string;
  Index: Integer;
  Value: string;
  Utf8, Latin1: TBytes;
begin
  for Mime in ClipboardTextFormats do
  begin
    Index := FindClipboardItem(Items, Mime);
    if Index >= 0 then
    begin
      Value := DecodeText(Mime, Items[Index].Bytes);
      Utf8 := TEncoding.UTF8.GetBytes(Value);
      Latin1 := EncodeLegacyText(Value);
      for Alias in ClipboardTextFormats do
        if FindClipboardItem(Items, Alias) < 0 then
          if LegacyText(Alias) then
            AddFormat(Items, Alias, Latin1)
          else
            AddFormat(Items, Alias, Utf8);
      Exit;
    end;
  end;
end;

function HasText: Boolean;
begin
  Result := Length(GAvailableFormats(ClipboardTextFormats)) > 0;
end;

function GetText: string;
var
  Mime: string;
  Bytes: TBytes;
begin
  for Mime in GAvailableFormats(ClipboardTextFormats) do
    if GReadFormat(Mime, Bytes) then
      Exit(DecodeText(Mime, Bytes));
  Result := '';
end;

procedure SetText(const Value: string);
var
  Items: TClipboardItems;
  Bytes: TBytes;
begin
  Bytes := TEncoding.UTF8.GetBytes(Value);
  if Length(Bytes) > ClipboardMaxBytes then
    Exit;
  AddFormat(Items, ClipboardTextFormats[0], Bytes);
  AddTextAliases(Items);
  GWriteFormats(Items);
end;

function HasImage: Boolean;
begin
  Result := Length(GAvailableFormats(ImageFormats)) > 0;
end;

function ReadImage(out Width, Height: Integer; out Pixels: TBytes): Boolean;
var
  Mime: string;
  Bytes: TBytes;
begin
  for Mime in GAvailableFormats(ImageFormats) do
    if GReadFormat(Mime, Bytes) and DecodeBitmapBytes(Bytes, MaxImagePixels, Width, Height, Pixels) then
      Exit(True);
  Result := False;
end;

procedure SetImage(Data: Pointer; W, H: Integer);
var
  Items: TClipboardItems;
  Bytes: TBytes;
begin
  if (Data = nil) or (W <= 0) or (H <= 0) or (Int64(W) * H > MaxImagePixels) then
    Exit;
  if EncodeBitmapPng(Data, W, H, ClipboardMaxBytes, Bytes) then
  begin
    AddFormat(Items, ImageFormats[0], Bytes);
    GWriteFormats(Items);
  end;
end;

function HasCustom(const Format: string): Boolean;
begin
  Result := (Format <> '') and (Length(GAvailableFormats([Format])) > 0);
end;

function ReadClipboard(const Mime: string; out Bytes: TBytes): Boolean;
begin
  Result := GReadFormat(Mime, Bytes);
end;

function AddCustom(var Items: TClipboardItems; Format: PChar; Data: Pointer; Size: Integer): Boolean;
var
  Bytes: TBytes;
begin
  Result := (Format <> nil) and (Format^ <> #0) and (Size >= 0) and (Size <= ClipboardMaxBytes) and
    ((Size = 0) or (Data <> nil));
  if not Result then
    Exit;
  SetLength(Bytes, Size);
  if Size > 0 then
    Move(Data^, Bytes[0], Size);
  AddFormat(Items, string(Format), Bytes);
end;

procedure WriteClipboard(const Mime: string; const Bytes: TBytes);
var
  Items: TClipboardItems;
begin
  AddFormat(Items, Mime, Bytes);
  AddTextAliases(Items);
  GWriteFormats(Items);
end;

procedure SetArray(Data: PFmuxClipboardDataArray; Count: Integer); cdecl;
var
  Items: TClipboardItems;
  Item: ^TFmuxClipboardData;
  I: Integer;
begin
  if (Data = nil) or (Count <= 0) then
    Exit;
  Item := Pointer(Data);
  for I := 1 to Count do
  begin
    if not AddCustom(Items, Item.Format, Item.Data, Item.Size) then
      Exit;
    Inc(Item);
  end;
  AddTextAliases(Items);
  GWriteFormats(Items);
end;

procedure AssignClipboardApi(AvailableFormats: TClipboardFormats; ReadFormat: TClipboardRead; WriteFormats: TClipboardWrite);
begin
  GAvailableFormats := AvailableFormats;
  GReadFormat := ReadFormat;
  GWriteFormats := WriteFormats;
  FireLinux.Api.FmuxClipboardSetArray := SetArray;
end;

end.

