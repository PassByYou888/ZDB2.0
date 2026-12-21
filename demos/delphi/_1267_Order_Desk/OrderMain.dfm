object OrderForm: TOrderForm
  Left = 0
  Top = 0
  Caption = #35746#21333#21488#65306#21333#22836#19982#26126#32454#24590#20040#19968#36215#29992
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
      Width = 600
      Height = 34
      Caption = #20004#24352#34920#65292#19968#26465#21629#65306#21333#22836#19982#26126#32454#24590#20040#19968#36215#29992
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
      Caption = #35746#21333#39029#20570#24471#20986#26469#19981#38590#65307#38590#30340#26159#19977#20010#20154#21516#26102#30475#21333#12289#19968#20010#20154#27491#22312#25913#21333#30340#26102#20505#65292#35841#34987#25377#20303#12289#25377#20303#26102#35828#20160#20040#12290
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
      Caption = #36825#19968#39029#25226#19977#20214#20107#25670#20986#26469#65306#20849#20139#35835#30340#25104#26412#12289#20889#21477#26564#30340#29420#21344#12289#26126#32454#25972#25209#30340#25552#20132#19982#22238#28378#12290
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
    TabOrder = 1
    object btnBuild: TButton
      Left = 12
      Top = 10
      Width = 208
      Height = 36
      Caption = #9312' '#24314#20004#34920#12289#36896#19977#21333
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      TabOrder = 0
      OnClick = On_Build
    end
    object btnShare: TButton
      Left = 228
      Top = 10
      Width = 178
      Height = 36
      Caption = #9313' '#20849#20139#27983#35272
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      TabOrder = 1
      OnClick = On_Share
    end
    object btnWrite: TButton
      Left = 414
      Top = 10
      Width = 196
      Height = 36
      Caption = #9314' '#29420#21344#20889#19982#25913#21517
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      TabOrder = 2
      OnClick = On_Write
    end
    object btnTrans: TButton
      Left = 618
      Top = 10
      Width = 196
      Height = 36
      Caption = #9315' '#26126#32454#20107#21153#22238#28378
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      TabOrder = 3
      OnClick = On_Trans
    end
    object btnTotal: TButton
      Left = 822
      Top = 10
      Width = 196
      Height = 36
      Caption = #9316' '#21512#35745#22238#22635
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      TabOrder = 4
      OnClick = On_Total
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
      Caption = #19977#24352#21333#65306#20808#30475#23427#20204#24590#20040#34987#35835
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
      Caption = #28857#12300#9313' '#20849#20139#27983#35272#12301#20808#30475#25104#26412#12290
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clGrayText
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
      200
      150
      110
      80
      270)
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
