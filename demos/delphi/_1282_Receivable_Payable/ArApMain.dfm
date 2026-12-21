object ArApForm: TArApForm
  Left = 0
  Top = 0
  Caption = #24448#26469#65306#21457#31080#12289#25910#27454#12289#26680#38144#19982#36134#40836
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
      Caption = #24448#26469#65306#38065#20808#20914#21738#24352#21333#65292#36134#40836#23601#20174#21738#22825#31639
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
      Caption = #23458#25143#27424#22810#23569#19981#26159#19968#21477#35805#65306#27599#24352#21457#31080#20914#20102#22810#23569#12289#21097#22810#23569#12289#36926#26399#20960#22825#65292#37117#35201#33021#19968#34892#19968#34892#25351#20986#26469#12290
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
      Caption = #9312#32#24314#26723#19982#24320#31080#32#9313#32#25910#27454#25353#21040#26399#26085#36880#24352#20914#25269#32#9314#32#22810#25910#30340#38065#36716#39044#25910#32#9315#32#36134#40836#20116#26723#32#9316#32#20004#24352#24658#31561#24335#23545#36134#12290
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
    object btnBook: TButton
      Left = 12
      Top = 10
      Width = 190
      Height = 36
      Caption = #9312#32#24314#26723#19982#24320#31080
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      TabOrder = 0
      OnClick = On_Book
    end
    object btnCash: TButton
      Left = 212
      Top = 10
      Width = 190
      Height = 36
      Caption = #9313#32#25910#27454#26680#38144
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      TabOrder = 1
      OnClick = On_Cash
    end
    object btnPrepay: TButton
      Left = 412
      Top = 10
      Width = 190
      Height = 36
      Caption = #9314#32#39044#25910
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      TabOrder = 2
      OnClick = On_Prepay
    end
    object btnAge: TButton
      Left = 612
      Top = 10
      Width = 190
      Height = 36
      Caption = #9315#32#36134#40836#20998#26512
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      TabOrder = 3
      OnClick = On_Age
    end
    object btnRec: TButton
      Left = 812
      Top = 10
      Width = 190
      Height = 36
      Caption = #9316#32#24448#26469#23545#36134
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      TabOrder = 4
      OnClick = On_Rec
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
      Caption = #24448#26469#65306#20808#35760#21457#31080#65292#20877#25353#21040#26399#26085#20914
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
      Caption = #28857#12300#9312#32#24314#26723#19982#24320#31080#12301#24320#22987#12290#20116#39029#36208#23436#65292#20004#24352#34920#33021#23545#19978#12290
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