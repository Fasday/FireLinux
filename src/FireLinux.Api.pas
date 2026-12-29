{ Public FireLinux desktop and bitmap operations. }
unit FireLinux.Api;

interface

uses
  System.Classes, System.Types, FMUX.Api;

// Catch an SDK or stale FMUX unit before its initialization loads libfmux.
{$IF Declared(FmuxInit)}
  {$MESSAGE FATAL 'Put src/Compatibility before the Delphi Linux64 library paths and rebuild all units.'}
{$ENDIF}

type
  TFmuxVersionInfo = FMUX.Api.TFmuxVersionInfo;

  TFmuxLog = procedure(Line: PChar); cdecl;
  TCaptureDeviceProc = procedure(Camera: Pointer; Identifier, Title, Description: PChar;
    IsDefault: Boolean; Context: Pointer); cdecl;
  TSampleReadyProc = procedure(Camera: Pointer; Width, Height: Integer; Pixels, Context: Pointer); cdecl;

function IsWayland: Boolean; cdecl;
function FmuxShiftStateToState(State: TShiftState): Integer;
procedure FmuxSetVersionInfo(var Version: TFmuxVersionInfo); cdecl;
procedure FmuxGetVersionInfo(var Version: TFmuxVersionInfo); cdecl;
function FmuxBitmapCreate(W, H: Integer; Pixels: Pointer): Pointer; cdecl;
procedure FmuxGetBitmapInfo(Image: Pointer; var W, H: Integer; var Pixels: Pointer); cdecl;
procedure FmuxCanvasDrawBitmap(Target, Image: Pointer; Source, Destination: TRectF; Alpha: Single; Fast: Boolean); cdecl;
procedure FmuxBitmapDestroy(Image: Pointer); cdecl;

var
  FmuxStartVideoCapture: function(Camera: Pointer; Receive: TSampleReadyProc; Context: Pointer): Boolean; cdecl;
  FmuxStopVideoCapture: function(Camera: Pointer): Boolean; cdecl;
  FmuxCaptureDeviceEnum: procedure(Visit: TCaptureDeviceProc; Context: Pointer); cdecl;
  IsBroadway: function: Boolean; cdecl;
  FmuxSetLog: procedure(Handler: TFmuxLog); cdecl;
  FmuxGetKeyState: function: Integer; cdecl;
  FmuxGetCursor, FmuxGetDefaultCursor, FmuxTakeScreenshot: function: Pointer; cdecl;
  FmuxGetCursorBitmap: function(var X, Y: Integer): Pointer; cdecl;
  FmuxGenKeyDown, FmuxGenKeyUp: function(Key: Cardinal; Character: Char; Modifiers: Integer): Boolean; cdecl;
  FmuxGenMouseMove, FmuxGenMouseWheel: function(X, Y: Single): Boolean; cdecl;
  FmuxGenMouseDown, FmuxGenMouseUp: function(Button: Integer): Boolean; cdecl;
  FmuxOpenFile, FmuxOpenUrl: procedure(Target: PChar); cdecl;
  FmuxGetFileType: function(Path: PChar): PChar; cdecl;
  FmuxGetFileIcon: function(Path: PChar; Pixels: Integer): Pointer; cdecl;
  FmuxGetFontCount: function: Integer; cdecl;
  FmuxGetFontName: function(Family: Integer): PChar; cdecl;
  FmuxAddCustomFont: function(Path: PChar): Integer; cdecl;
  FmuxAddCustomFontFromData: function(Buffer: Pointer; Size: Integer): Integer; cdecl;
  FmuxFilesDialog: function(Caption, Filters, Name, Directory, Output: PChar; Capacity: Integer;
    var Selected: Integer; Flags: Integer): Boolean; cdecl;
  FmuxBeginDragDrop: procedure(Window, Payload, Image: Pointer); cdecl;

type
  TFmuxClipboardData = record
    Format: PChar;
    Data: Pointer;
    Size: Integer;
  end;
  TFmuxClipboardDataArray = array[0..0] of TFmuxClipboardData;
  PFmuxClipboardDataArray = ^TFmuxClipboardDataArray;
  TFmuxMenuClick = procedure(Context: Pointer); cdecl;
  TFmuxMenuItem = record
    Text: PChar;
    ShortCut: Integer;
    Data: Pointer;
    Visible, Checked, Radio: Boolean;
    Click: TFmuxMenuClick;
  end;
  PFmuxMenuItem = ^TFmuxMenuItem;
  TFmuxPrintProc = procedure(Index: Integer; Instance, Canvas: Pointer); cdecl;

var
  FmuxPrinterRun: function(ShowDialog: Boolean; Pages: Integer; Instance: Pointer; Render: TFmuxPrintProc): Boolean; cdecl;
  FmuxClipboardSetArray: procedure(Items: PFmuxClipboardDataArray; Length: Integer); cdecl;
  FmuxCreateMenu, FmuxCreateMainMenu: function(Window: Pointer): Pointer; cdecl;
  FmuxCreateMenuItem: function(Info: PFmuxMenuItem): Pointer; cdecl;
  FmuxUpdateMenuItem: function(Handle: Pointer; Info: PFmuxMenuItem): Pointer; cdecl;
  FmuxMenuAddItem, FmuxSetSubmenu: procedure(Parent, Child: Pointer); cdecl;

procedure FmuxSetWindowIcon(Window, Bits: Pointer; Size: Integer);

implementation

uses
  FireLinux.Backend, FireLinux.Bitmaps, FireLinux.Fmux;

var
  VersionInfo: TFmuxVersionInfo;

function IsWayland: Boolean;
begin
  Result := (Driver <> nil) and Driver.IsWayland;
end;

function FmuxShiftStateToState(State: TShiftState): Integer;
begin
  Result := InputState(State);
end;

procedure FmuxSetVersionInfo(var Version: TFmuxVersionInfo);
begin
  VersionInfo := Version;
end;

procedure FmuxGetVersionInfo(var Version: TFmuxVersionInfo);
begin
  Version := VersionInfo;
end;

function FmuxBitmapCreate(W, H: Integer; Pixels: Pointer): Pointer;
begin
  Result := BitmapCreate(W, H, Pixels);
end;

procedure FmuxGetBitmapInfo(Image: Pointer; var W, H: Integer; var Pixels: Pointer);
begin
  GetBitmapInfo(Image, W, H, Pixels);
end;

procedure FmuxCanvasDrawBitmap(Target, Image: Pointer; Source, Destination: TRectF; Alpha: Single; Fast: Boolean);
begin
  CanvasDrawBitmap(Target, Image, Source, Destination, Alpha, Fast);
end;

procedure FmuxBitmapDestroy(Image: Pointer);
begin
  BitmapDestroy(Image);
end;

procedure FmuxSetWindowIcon(Window, Bits: Pointer; Size: Integer);
begin
  Driver.SetWindowIcon(Window, Bits, Size);
end;

end.
