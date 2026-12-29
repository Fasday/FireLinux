unit FireLinux.Backend;

interface

uses
  System.Classes, System.Types, System.UITypes, FMX.Types, FMX.Forms;

{$SCOPEDENUMS ON}
type
  TPointerAction = (Move, Down, Up, Scroll);
  TKeyAction = (Down, Up);
  TContactAction = (TouchBegin, TouchUpdate, TouchEnd, Cancel);
  TGesturePhase = (Start, Update, Finish);
  TDropAction = (Over, Drop, Cancel);
  TGestureDelta = record
    Offset, Angle: Single;
  end;

  TOutputInfo = record
    BoundsRect, WorkareaRect, PhysicalBounds: TRect;
    Primary: Boolean;
    Scale: Single;
  end;
  POutputInfo = ^TOutputInfo;

  TLoopCallback = procedure;
  TTimerCallback = procedure(Data, Code: Pointer);
  TModalCallback = procedure(Data: Pointer; var Value: Integer);
  TPreeditCallback = procedure(Data: Pointer; Text: PChar); cdecl;

  // The form owns the native window. Backends retain this value until detaching input.
  TWindowBinding = record
    Data: Pointer;
    Bounds: TRectF;
    Title: string;
    BorderStyle: TFmxFormBorderStyle;
    Popup, StayOnTop, Transparent, GPUSurface: Boolean;
    SystemMenuIcon, MinimizeIcon, MaximizeIcon: Boolean;
    Paint: procedure(Data, Context: Pointer; const Dirty: TRectF);
    Activate: procedure(Data: Pointer; Active: Boolean);
    Close: procedure(Data: Pointer);
    BoundsChanged: procedure(Data: Pointer; Bounds: TRectF);
    StateChanged: procedure(Data: Pointer; State: TWindowState);
    Key: procedure(Data: Pointer; Action: TKeyAction; Key: Word; Ch: Char; Modifiers: Integer);
    Motion: procedure(Data: Pointer; Action: TPointerAction; X, Y: Single; Modifiers: Integer);
    Touch: procedure(Data: Pointer; Action: TContactAction; X, Y: Single; Id: NativeInt);
    Gesture: procedure(Data: Pointer; Kind: TInteractiveGesture; Phase: TGesturePhase; var Delta: TGestureDelta);
  end;

  // There is one display connection per application. Both drivers must implement
  // the complete contract; selection happens before FMX creates its first form.
  TDisplayDriver = class abstract
  public
    class procedure ConnectDisplay; virtual; abstract;
    class function IsWayland: Boolean; virtual; abstract;
    class procedure RunLoop(Idle: TLoopCallback); virtual; abstract;
    class procedure StopLoop; virtual; abstract;
    class function Pump(Timeout: Integer): Boolean; virtual; abstract;
    class procedure Wake(Proc: TLoopCallback); virtual; abstract;
    class function AddTimer(Interval: Integer; Proc: TTimerCallback; Data, Code: Pointer): NativeInt; virtual; abstract;
    class function RemoveTimer(Timer: NativeInt): Boolean; virtual; abstract;
    class function CreateWindow(const Info: TWindowBinding): Pointer; virtual; abstract;
    class procedure DestroyWindow(Wnd: Pointer); virtual; abstract;
    class procedure SetMainWindow(Wnd: Pointer); virtual; abstract;
    class procedure ShowWindow(Wnd: Pointer; Show: Boolean); virtual; abstract;
    class procedure SetWindowState(Wnd: Pointer; State: TWindowState); virtual; abstract;
    class procedure SetWindowTitle(Wnd: Pointer; Title: PChar); virtual; abstract;
    class procedure SetWindowIcon(Wnd, Data: Pointer; Size: Integer); virtual; abstract;
    class procedure ActivateWindow(Wnd: Pointer); virtual; abstract;
    class procedure WindowBringToFront(Wnd: Pointer); virtual;
    class procedure WindowSendToBack(Wnd: Pointer); virtual; abstract;
    class function ShowModal(Wnd: Pointer; Proc: TModalCallback): Integer; virtual; abstract;
    class function GetWindowNativeHandle(Wnd: Pointer): Pointer; virtual; abstract;
    class procedure GetWindowRect(Wnd: Pointer; var R: TRectF); virtual; abstract;
    class procedure SetWindowRect(Wnd: Pointer; R: TRectF); virtual; abstract;
    class procedure GetClientSize(Wnd: Pointer; var R: TPointF); virtual; abstract;
    class procedure SetClientSize(Wnd: Pointer; R: TPointF); virtual; abstract;
    class function ClientToScreen(Wnd: Pointer; Point: TPointF): TPointF; virtual; abstract;
    class function ScreenToClient(Wnd: Pointer; Point: TPointF): TPointF; virtual; abstract;
    class function GetWindowScale(Wnd: Pointer): Single; virtual; abstract;
    class function GetWindowFullScreen(Wnd: Pointer): Boolean; virtual; abstract;
    class procedure SetWindowFullScreen(Wnd: Pointer; Value: Boolean); virtual; abstract;
    class procedure InvalidateRect(Wnd: Pointer; R: TRectF); virtual; abstract;
    class procedure ProcessUpdates(Wnd: Pointer); virtual; abstract;
    class procedure SetCapture(Wnd: Pointer); virtual; abstract;
    class procedure ReleaseCapture(Wnd: Pointer); virtual; abstract;
    class function GetMousePos: TPointF; virtual; abstract;
    class function TakeScreenshot: Pointer; virtual; abstract;
    class procedure SetCursor(Cursor: Integer); virtual; abstract;
    class function GetScreenSize: TPointF; virtual; abstract;
    class function GetScreenScale: Single; virtual; abstract;
    class function GetDisplayInfo(Info: POutputInfo; Index: Integer): Integer; virtual; abstract;
    class function GetDisplayFromWindow(Wnd: Pointer): Integer; virtual; abstract;
    class function GetDisplayFromPoint(Point: TPoint): Integer; virtual; abstract;
    class procedure ImeEnterControl(Wnd: Pointer; Start, Change, Commit: TPreeditCallback; Rect: TRect; Data: Pointer); virtual; abstract;
    class procedure ImeExitControl(Wnd: Pointer); virtual; abstract;
    class procedure ImeSetCaretPos(Value: TPoint); virtual; abstract;
  end;
  TDisplayDriverClass = class of TDisplayDriver;

var
  Driver: TDisplayDriverClass;

const
  FMUX_STATE_SHIFT = $01;
  FMUX_STATE_ALT = $02;
  FMUX_STATE_CTRL = $04;
  FMUX_STATE_LEFT = $08;
  FMUX_STATE_RIGHT = $10;
  FMUX_STATE_MIDDLE = $20;
  FMUX_STATE_DOUBLE = $40;
  FMUX_STATE_SUPER = $80;

function InputModifiers(Bits: Integer): TShiftState;
function InputState(const Modifiers: TShiftState): Integer;
function InputButton(Bits: Integer): TMouseButton;

implementation

class procedure TDisplayDriver.WindowBringToFront(Wnd: Pointer);
begin
  ActivateWindow(Wnd);
end;

const
  // FMUX bit 7 is Super. Delphi places touch and pen before ssCommand.
  InputFlags: array[0..7] of TShiftStateItem = (ssShift, ssAlt, ssCtrl, ssLeft, ssRight, ssMiddle, ssDouble, ssCommand);

function InputModifiers(Bits: Integer): TShiftState;
begin
  Result := [];
  for var I := Low(InputFlags) to High(InputFlags) do
    if Bits and (1 shl I) <> 0 then
      Include(Result, InputFlags[I]);
end;

function InputState(const Modifiers: TShiftState): Integer;
begin
  Result := 0;
  for var I := Low(InputFlags) to High(InputFlags) do
    if InputFlags[I] in Modifiers then
      Result := Result or (1 shl I);
end;

function InputButton(Bits: Integer): TMouseButton;
begin
  if Bits and FMUX_STATE_RIGHT <> 0 then
    Exit(TMouseButton.mbRight);
  if Bits and FMUX_STATE_MIDDLE <> 0 then
    Exit(TMouseButton.mbMiddle);
  Result := TMouseButton.mbLeft;
end;

end.
