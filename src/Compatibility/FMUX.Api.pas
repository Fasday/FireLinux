{ Linux64 ABI for FireMonkey and third-party components. }
unit FMUX.Api;

interface

uses System.Classes, System.Types;

type
  TFmuxVersionInfo = record
    Major, Minor, Build: Cardinal;
    Extra: array[0..100] of Byte;
  end;

var
  FmuxSetVersionInfo: procedure(var Version: TFmuxVersionInfo); cdecl;
  IsWayland: function: Boolean; cdecl;
  FmuxBitmapCreate: function(W, H: Integer; Pixels: Pointer): Pointer; cdecl;
  FmuxBitmapDestroy: procedure(Image: Pointer); cdecl;
  FmuxGetBitmapInfo: procedure(Image: Pointer; var W, H: Integer; var Pixels: Pointer); cdecl;
  FmuxCanvasDrawBitmap: procedure(Target, Image: Pointer; Source, Destination: TRectF; Alpha: Single; Fast: Boolean); cdecl;

  FmuxOpenFile, FmuxOpenUrl: procedure(Target: PChar); cdecl;
  FmuxGetFileType: function(Path: PChar): PChar; cdecl;
  FmuxGetFileIcon: function(Path: PChar; Pixels: Integer): Pointer; cdecl;
  FmuxGenKeyDown, FmuxGenKeyUp: function(Key: Cardinal; Character: Char; Modifiers: Integer): Boolean; cdecl;
  FmuxGetFontCount: function: Integer; cdecl;
  FmuxGetFontName: function(Index: Integer): PChar; cdecl;
  FmuxAddCustomFont: function(Path: PChar): Integer; cdecl;
  FmuxAddCustomFontFromData: function(Buffer: Pointer; Size: Integer): Integer; cdecl;

function FmuxShiftStateToState(State: TShiftState): Integer;

implementation

uses FireLinux.Api, FireLinux.Shell, FireLinux.FontManager;

function FmuxShiftStateToState(State: TShiftState): Integer;
begin
  Result := FireLinux.Api.FmuxShiftStateToState(State);
end;

// Driver selection can finish after unit initialization or fall back to X11.
function KeyDown(Key: Cardinal; Character: Char; Modifiers: Integer): Boolean; cdecl;
begin
  Result := Assigned(FireLinux.Api.FmuxGenKeyDown) and FireLinux.Api.FmuxGenKeyDown(Key, Character, Modifiers);
end;

function KeyUp(Key: Cardinal; Character: Char; Modifiers: Integer): Boolean; cdecl;
begin
  Result := Assigned(FireLinux.Api.FmuxGenKeyUp) and FireLinux.Api.FmuxGenKeyUp(Key, Character, Modifiers);
end;

initialization
  FmuxSetVersionInfo := FireLinux.Api.FmuxSetVersionInfo;
  IsWayland := FireLinux.Api.IsWayland;
  FmuxBitmapCreate := FireLinux.Api.FmuxBitmapCreate;
  FmuxBitmapDestroy := FireLinux.Api.FmuxBitmapDestroy;
  FmuxGetBitmapInfo := FireLinux.Api.FmuxGetBitmapInfo;
  FmuxCanvasDrawBitmap := FireLinux.Api.FmuxCanvasDrawBitmap;

  // Components can call these before platform registration fills the public API variables.
  FmuxOpenFile := FireLinux.Shell.OpenFile;
  FmuxOpenUrl := FireLinux.Shell.OpenUrl;
  FmuxGetFileType := FireLinux.Shell.GetFileType;
  FmuxGetFileIcon := FireLinux.Shell.GetFileIcon;
  FmuxGenKeyDown := KeyDown;
  FmuxGenKeyUp := KeyUp;
  FmuxGetFontCount := FireLinux.FontManager.GetFontCount;
  FmuxGetFontName := FireLinux.FontManager.GetFontName;
  FmuxAddCustomFont := FireLinux.FontManager.AddCustomFont;
  FmuxAddCustomFontFromData := FireLinux.FontManager.AddCustomFontFromData;

end.
