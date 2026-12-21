object ToolForm: TToolForm
  Left = 0
  Top = 0
  ClientHeight = 744
  ClientWidth = 1280
  Constraints.MinHeight = 700
  Constraints.MinWidth = 1000
  Color = clBtnFace
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -16
  Font.Name = 'Microsoft YaHei UI'
  Font.Style = []
  OldCreateOrder = False
  Position = poScreenCenter
  OnClose = FormClose
  OnCreate = FormCreate
  OnResize = FormResize
  PixelsPerInch = 96
  TextHeight = 21
  object pnlTop: TPanel
    Left = 0
    Top = 0
    Width = 1280
    Height = 112
    Align = alTop
    BevelOuter = bvNone
    Color = clWhite
    ParentBackground = False
    TabOrder = 0
    object lblTitle: TLabel
      Left = 16
      Top = 10
      Width = 700
      Height = 34
      Caption = 'title'
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -26
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = [fsBold]
      ParentFont = False
    end
    object lblPain: TLabel
      Left = 16
      Top = 48
      Width = 1240
      Height = 24
      Anchors = [akLeft, akTop, akRight]
      Caption = 'pain'
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 6579300
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
    end
    object lblRule: TLabel
      Left = 16
      Top = 80
      Width = 1240
      Height = 22
      Anchors = [akLeft, akTop, akRight]
      Caption = 'rule'
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 6579300
      Font.Height = -14
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
    end
  end
  object pnlButtons: TPanel
    Left = 0
    Top = 112
    Width = 1280
    Height = 58
    Align = alTop
    BevelOuter = bvNone
    Color = 15790320
    ParentBackground = False
    TabOrder = 1
    object btnBuild: TButton
      Left = 12
      Top = 10
      Width = 208
      Height = 36
      Caption = 'b1'
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      TabOrder = 0
      OnClick = On_Build
    end
    object btnQuery: TButton
      Left = 228
      Top = 10
      Width = 178
      Height = 36
      Caption = 'b2'
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      TabOrder = 1
      OnClick = On_Query
    end
    object btnMeta: TButton
      Left = 414
      Top = 10
      Width = 196
      Height = 36
      Caption = 'b3'
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      TabOrder = 2
      OnClick = On_Meta
    end
    object btnFail: TButton
      Left = 618
      Top = 10
      Width = 196
      Height = 36
      Caption = 'b4'
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      TabOrder = 3
      OnClick = On_Fail
    end
    object btnScript: TButton
      Left = 822
      Top = 10
      Width = 196
      Height = 36
      Caption = 'b5'
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      TabOrder = 4
      OnClick = On_Script
    end
  end
  object pnlCmd: TPanel
    Left = 0
    Top = 170
    Width = 1280
    Height = 52
    Align = alTop
    BevelOuter = bvNone
    Color = clWhite
    ParentBackground = False
    TabOrder = 2
    object lblCmdHint: TLabel
      Left = 16
      Top = 16
      Width = 96
      Height = 22
      AutoSize = False
      Caption = 'hint'
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 6579300
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
    end
    object edCmd: TEdit
      Left = 120
      Top = 12
      Width = 900
      Height = 30
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Consolas'
      Font.Style = []
      ParentFont = False
      TabOrder = 0
      Text = 'x'
    end
    object btnRun: TButton
      Left = 1040
      Top = 10
      Width = 120
      Height = 34
      Anchors = [akTop, akRight]
      Caption = 'run'
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      TabOrder = 1
      OnClick = On_Run
    end
  end
  object pnlCard: TPanel
    Left = 880
    Top = 222
    Width = 400
    Height = 466
    Align = alRight
    BevelOuter = bvNone
    Color = 15329769
    ParentBackground = False
    TabOrder = 3
    object lblVerdict: TLabel
      Left = 18
      Top = 14
      Width = 364
      Height = 84
      Caption = 'verdict'
      AutoSize = False
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -21
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = [fsBold]
      ParentFont = False
      WordWrap = True
    end
    object lblSub: TLabel
      Left = 18
      Top = 102
      Width = 364
      Height = 56
      Caption = 'sub'
      AutoSize = False
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 4210752
      Font.Height = -15
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      WordWrap = True
    end
    object mmoOut: TMemo
      Left = 16
      Top = 168
      Width = 368
      Height = 284
      Anchors = [akLeft, akTop, akRight, akBottom]
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Consolas'
      Font.Style = []
      ParentFont = False
      ScrollBars = ssBoth
      TabOrder = 0
      WordWrap = False
    end
  end
  object sgCells: TStringGrid
    Left = 0
    Top = 222
    Width = 880
    Height = 466
    Align = alClient
    ColCount = 6
    DefaultRowHeight = 28
    FixedCols = 0
    RowCount = 2
    Font.Charset = DEFAULT_CHARSET
    Font.Color = clWindowText
    Font.Height = -16
    Font.Name = 'Microsoft YaHei UI'
    Font.Style = []
    ParentFont = False
    TabOrder = 4
    OnSelectCell = Grid_Select
  end
  object sbStatus: TStatusBar
    Left = 0
    Top = 716
    Width = 1280
    Height = 28
    Align = alBottom
    Panels = <>
    SimplePanel = True
  end
end
