object CloseForm: TCloseForm
  Left = 0
  Top = 0
  ClientHeight = 744
  ClientWidth = 1280
  Constraints.MinHeight = 680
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
    Height = 118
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
      Width = 1220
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
      Top = 82
      Width = 1220
      Height = 22
      Anchors = [akLeft, akTop, akRight]
      Caption = 'rule'
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 8421504
      Font.Height = -14
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
    end
  end
  object pnlButtons: TPanel
    Left = 0
    Top = 118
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
    object btnClose: TButton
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
      OnClick = On_Close
    end
    object btnRerun: TButton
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
      OnClick = On_Rerun
    end
    object btnGuard: TButton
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
      OnClick = On_Guard
    end
    object btnWalk: TButton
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
      OnClick = On_Walk
    end
  end
  object pnlCard: TPanel
    Left = 940
    Top = 176
    Width = 340
    Height = 540
    Align = alRight
    BevelOuter = bvNone
    Color = 15333352
    ParentBackground = False
    TabOrder = 2
    object lblVerdict: TLabel
      Left = 20
      Top = 18
      Width = 300
      Height = 62
      Caption = 'verdict'
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 2578236
      Font.Height = -21
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = [fsBold]
      ParentFont = False
      WordWrap = True
    end
    object lblSub: TLabel
      Left = 20
      Top = 86
      Width = 300
      Height = 56
      Caption = 'sub'
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 6579300
      Font.Height = -15
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      WordWrap = True
    end
    object mmoDetail: TMemo
      Left = 16
      Top = 150
      Width = 288
      Height = 370
      BorderStyle = bsNone
      Color = 15333352
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -14
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      Lines.Strings = (
        '')
      ParentFont = False
      ReadOnly = True
      ScrollBars = ssVertical
      WordWrap = True
      TabOrder = 0
    end
  end
  object sgCells: TStringGrid
    Left = 0
    Top = 176
    Width = 940
    Height = 540
    Align = alClient
    ColCount = 6
    ColWidths = (
      110
      240
      200
      80
      80
      210)
    DefaultRowHeight = 26
    FixedCols = 0
    RowCount = 2
    FixedRows = 1
    Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect]
    TabOrder = 3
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
