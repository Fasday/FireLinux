unit FMX.Clipboard.Linux;

interface

implementation

uses
  System.SysUtils, System.Classes, System.Rtti, FMX.Platform, FMX.Types, FMX.Graphics,
  FMX.Surfaces, FMX.Clipboard, FireLinux.Clipboard;

type
  TClipboardService = class(TInterfacedObject, IFMXClipboardService, IFMXExtendedClipboardService)
  private
    FFormats: TStringList;
    function RequireFormat(const Name: string): Integer;
  public
    constructor Create;
    destructor Destroy; override;
    function GetClipboard: TValue;
    procedure SetClipboard(Value: TValue);
    function HasText: Boolean;
    function GetText: string;
    procedure SetText(const Value: string; Sensitive: Boolean);
    function HasImage: Boolean;
    function GetImage: TBitmapSurface;
    procedure SetImage(const Value: TBitmapSurface);
    procedure RegisterCustomFormat(const Name: string);
    procedure UnregisterCustomFormat(const Name: string);
    function IsCustomFormatRegistered(const Name: string): Boolean;
    function HasCustomFormat(const Name: string): Boolean;
    function GetCustomFormat(const Name: string; const Stream: TStream): Boolean;
    procedure SetCustomFormat(const Name: string; const Stream: TStream);
  end;

constructor TClipboardService.Create;
begin
  inherited;
  FFormats := TStringList.Create;
  FFormats.CaseSensitive := True;
end;

destructor TClipboardService.Destroy;
begin
  FFormats.Free;
  inherited;
end;

function TClipboardService.GetClipboard: TValue;
begin
  if HasText then
    Exit(TValue.From<string>(GetText));
  if HasImage then
    Exit(TValue.From<TBitmapSurface>(GetImage));
  Result := TValue.Empty;
end;

procedure TClipboardService.SetClipboard(Value: TValue);
begin
  if Value.IsType<TBitmapSurface> then
    SetImage(Value.AsType<TBitmapSurface>)
  else if Value.IsType<TBitmap> then
  begin
    var Image := TBitmapSurface.Create;
    try
      Image.Assign(Value.AsType<TBitmap>);
      SetImage(Image);
    finally
      Image.Free;
    end;
  end
  else
    SetText(Value.ToString, False);
end;

function TClipboardService.HasText: Boolean;
begin
  Result := FireLinux.Clipboard.HasText;
end;

function TClipboardService.GetText: string;
begin
  Result := FireLinux.Clipboard.GetText;
end;

procedure TClipboardService.SetText(const Value: string; Sensitive: Boolean);
begin
  FireLinux.Clipboard.SetText(Value);
end;

function TClipboardService.HasImage: Boolean;
begin
  Result := FireLinux.Clipboard.HasImage;
end;

function TClipboardService.GetImage: TBitmapSurface;
var
  Pixels: TBytes;
  W, H: Integer;
begin
  if not ReadImage(W, H, Pixels) then
    Exit(nil);
  Result := TBitmapSurface.Create;
  try
    Result.SetSize(W, H, TPixelFormat.BGRA);
    for var Y := 0 to H - 1 do
      Move(Pixels[Y * W * 4], Result.Scanline[Y]^, W * 4);
  except
    Result.Free;
    raise;
  end;
end;

procedure TClipboardService.SetImage(const Value: TBitmapSurface);
begin
  if (Value = nil) or (Value.Bits = nil) then
    Exit;
  if (Value.PixelFormat = TPixelFormat.BGRA) and (Value.Pitch = Value.Width * 4) then
    FireLinux.Clipboard.SetImage(Value.Bits, Value.Width, Value.Height)
  else
  begin
    var Image := TBitmapSurface.Create;
    try
      Image.StretchFrom(Value, Value.Width, Value.Height, TPixelFormat.BGRA);
      FireLinux.Clipboard.SetImage(Image.Bits, Image.Width, Image.Height);
    finally
      Image.Free;
    end;
  end;
end;

function TClipboardService.RequireFormat(const Name: string): Integer;
begin
  Result := FFormats.IndexOf(Name);
  if Result < 0 then
    raise EClipboardFormatNotRegistered.Create(Name);
end;

procedure TClipboardService.RegisterCustomFormat(const Name: string);
begin
  if (Name = '') or Name.Contains(#0) or IsCustomFormatRegistered(Name) then
    raise EClipboardFormatRegisterError.Create(Name);
  FFormats.Add(Name);
end;

procedure TClipboardService.UnregisterCustomFormat(const Name: string);
begin
  FFormats.Delete(RequireFormat(Name));
end;

function TClipboardService.IsCustomFormatRegistered(const Name: string): Boolean;
begin
  Result := FFormats.IndexOf(Name) >= 0;
end;

function TClipboardService.HasCustomFormat(const Name: string): Boolean;
begin
  RequireFormat(Name);
  Result := HasCustom(Name);
end;

function TClipboardService.GetCustomFormat(const Name: string; const Stream: TStream): Boolean;
var
  Data: TBytes;
begin
  RequireFormat(Name);
  Result := ReadClipboard(Name, Data);
  if Result and (Length(Data) > 0) then
    Stream.WriteBuffer(Data[0], Length(Data));
end;

procedure TClipboardService.SetCustomFormat(const Name: string; const Stream: TStream);
var
  Data: TBytes;
begin
  RequireFormat(Name);
  var Count := Stream.Size - Stream.Position;
  if (Count < 0) or (Count > ClipboardMaxBytes) then
    raise EClipboardError.Create('Invalid clipboard transfer length');
  SetLength(Data, Count);
  if Count > 0 then
    Stream.ReadBuffer(Data[0], Count);
  WriteClipboard(Name, Data);
end;

procedure RegisterClipboard;
begin
  var Service := TClipboardService.Create;
  TPlatformServices.Current.AddPlatformService(IFMXClipboardService, Service);
  TPlatformServices.Current.AddPlatformService(IFMXExtendedClipboardService, Service);
end;

initialization
  RegisterClipboard;

end.
