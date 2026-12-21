object ThreadForm: TThreadForm
  Left = 0
  Top = 0
  Caption = #22810#32447#31243#26597#35810#65306#19977#31181#24418#24577#65292#20004#31181#19981#34892
  ClientHeight = 740
  ClientWidth = 1280
  Color = clBtnFace
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -16
  Font.Name = 'Microsoft YaHei UI'
  Font.Style = []
  OldCreateOrder = False
  Constraints.MinHeight = 779
  Constraints.MinWidth = 1296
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
      Width = 900
      Height = 34
      Caption = #19968#20010#32447#31243#33021#19981#33021#26597#65292#21644#22235#20010#32447#31243#33021#19981#33021#19968#36215#26597#65292#26159#20004#20214#20107
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -26
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = [fsBold]
      ParentFont = False
    end
    object lblPain: TLabel
      Anchors = [akLeft, akTop, akRight]
      Left = 16
      Top = 48
      Width = 1220
      Height = 24
      Caption = #22235#31181#24418#24577#22312#21516#19968#24352#32#50#48#44#48#48#48#32#34892#34920#19978#23454#27979#65306#27599#32447#31243#19968#20010#21482#35835#32#100#97#116#97#115#101#116#12289#27599#32447#31243#19968#20010#32#83#81#76#32#20250#35805#12289#20889#32773#19982#35835#32773#24182#23384#12289#21333#32447#31243#22522#20934#12290
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 6579300
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
    end
    object lblRule: TLabel
      Anchors = [akLeft, akTop, akRight]
      Left = 16
      Top = 82
      Width = 1220
      Height = 22
      Caption = #9312#32#24314#36134#32#50#48#44#48#48#48#32#34892#32#9313#32#52#32#32447#31243#24182#21457#21482#35835#32#9314#32#52#32#20010#32#83#81#76#32#20250#35805#32#9315#32#20889#32773#31383#21475#32#9316#32#32467#35770#27719#24635
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 8421504
      Font.Height = -16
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
    TabOrder = 1
    object btnBuild: TButton
      Left = 12
      Top = 10
      Width = 190
      Height = 36
      Caption = #9312#32#24314#36134
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      TabOrder = 0
      OnClick = On_Build
    end
    object btnConcurrent: TButton
      Left = 212
      Top = 10
      Width = 190
      Height = 36
      Caption = #9313#32#24182#21457#26597#35810
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      TabOrder = 1
      OnClick = On_Concurrent
    end
    object btnSessions: TButton
      Left = 412
      Top = 10
      Width = 190
      Height = 36
      Caption = #9314#32#83#81#76#32#20250#35805
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      TabOrder = 2
      OnClick = On_Sessions
    end
    object btnWriter: TButton
      Left = 612
      Top = 10
      Width = 190
      Height = 36
      Caption = #9315#32#20889#32773#31383#21475
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      TabOrder = 3
      OnClick = On_Writer
    end
    object btnSummary: TButton
      Left = 812
      Top = 10
      Width = 190
      Height = 36
      Caption = #9316#32#32467#35770
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      TabOrder = 4
      OnClick = On_Summary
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
      Caption = #22810#32447#31243#26597#65306#19977#31181#24418#24577#65292#20004#31181#19981#34892
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 4226880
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
      Caption = #28857#12300#9312#32#24314#36134#12301#65292#20877#19968#39029#19968#39029#24448#19979#36208#12290
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clGrayText
      Font.Height = -16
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
      Font.Height = -16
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
      120
      230
      150
      130
      110
      200)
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
    Top = 712
    Width = 1280
    Height = 28
    Align = alBottom
    Panels = <>
    SimplePanel = True
  end
end