object Doc_Form: TDoc_Form
  Left = 0
  Top = 0
  Caption = #21333#25454#20013#24515
  ClientHeight = 680
  ClientWidth = 1080
  Color = clWhite
  Font.Charset = GB2312_CHARSET
  Font.Color = clWindowText
  Font.Height = -13
  Font.Name = #24494#36719#38597#40657
  Font.Style = []
  Position = poScreenCenter
  OnClose = FormClose
  OnCreate = FormCreate
  OnShow = FormShow
  TextHeight = 17
  object pnlTop: TPanel
    Left = 0
    Top = 0
    Width = 1080
    Height = 92
    Align = alTop
    BevelOuter = bvNone
    Color = 15921906
    ParentBackground = False
    ParentColor = False
    TabOrder = 0
    object lblTitle: TLabel
      Left = 18
      Top = 10
      Width = 140
      Height = 24
      Caption = #21333#25454#20013#24515
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -19
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
    end
    object lblKind: TLabel
      Left = 150
      Top = 16
      Width = 60
      Height = 17
      Caption = #31867#22411
    end
    object lblState: TLabel
      Left = 340
      Top = 16
      Width = 60
      Height = 17
      Caption = #29366#24577
    end
    object lblFrom: TLabel
      Left = 530
      Top = 16
      Width = 60
      Height = 17
      Caption = #26085#26399#20174
    end
    object lblTo: TLabel
      Left = 700
      Top = 16
      Width = 40
      Height = 17
      Caption = #21040
    end
    object cbKind: TComboBox
      Left = 150
      Top = 38
      Width = 170
      Height = 25
      Style = csDropDownList
      TabOrder = 0
      OnChange = btnRefreshClick
    end
    object cbState: TComboBox
      Left = 340
      Top = 38
      Width = 170
      Height = 25
      Style = csDropDownList
      TabOrder = 1
      OnChange = btnRefreshClick
    end
    object edFrom: TEdit
      Left = 530
      Top = 38
      Width = 150
      Height = 25
      TabOrder = 2
    end
    object edTo: TEdit
      Left = 700
      Top = 38
      Width = 150
      Height = 25
      TabOrder = 3
    end
    object btnPost: TButton
      Left = 868
      Top = 10
      Width = 96
      Height = 32
      Anchors = [akTop, akRight]
      Caption = #23457#26680#36807#36134
      TabOrder = 4
      OnClick = btnPostClick
    end
    object btnReverse: TButton
      Left = 868
      Top = 50
      Width = 96
      Height = 32
      Anchors = [akTop, akRight]
      Caption = #20914#32418
      TabOrder = 5
      OnClick = btnReverseClick
    end
    object btnDrop: TButton
      Left = 970
      Top = 10
      Width = 96
      Height = 32
      Anchors = [akTop, akRight]
      Caption = #21024#38500#33609#31295
      TabOrder = 6
      OnClick = btnDropClick
    end
    object btnClose: TButton
      Left = 970
      Top = 50
      Width = 96
      Height = 32
      Anchors = [akTop, akRight]
      Caption = #20851#38381
      TabOrder = 7
      OnClick = btnCloseClick
    end
  end
  object pnlBottom: TPanel
    Left = 0
    Top = 468
    Width = 1080
    Height = 212
    Align = alBottom
    BevelOuter = bvNone
    Color = 16448250
    ParentBackground = False
    ParentColor = False
    TabOrder = 1
    object lblLines: TLabel
      Left = 14
      Top = 6
      Width = 120
      Height = 17
      Caption = #20998#24405#26126#32454
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
    end
    object sgLines: TStringGrid
      Left = 14
      Top = 28
      Width = 1052
      Height = 130
      Anchors = [akLeft, akTop, akRight, akBottom]
      ColCount = 6
      DefaultRowHeight = 24
      FixedCols = 0
      RowCount = 2
      Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect, goColSizing, goRowSelect]
      TabOrder = 0
      ColWidths = (
        80
        260
        80
        90
        100
        100)
    end
    object lblStatus: TLabel
      Left = 14
      Top = 166
      Width = 1052
      Height = 34
      AutoSize = False
      Anchors = [akLeft, akTop, akRight]
      Caption = #29366#24577
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -12
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
      WordWrap = True
    end
    object btnRefresh: TButton
      Left = 966
      Top = 4
      Width = 100
      Height = 24
      Anchors = [akTop, akRight]
      Caption = #21047#26032
      TabOrder = 1
      OnClick = btnRefreshClick
    end
  end
  object sgDocs: TStringGrid
    Left = 0
    Top = 92
    Width = 1080
    Height = 376
    Align = alClient
    ColCount = 8
    DefaultRowHeight = 24
    FixedCols = 0
    RowCount = 2
    Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect, goColSizing, goRowSelect]
    TabOrder = 2
    OnSelectCell = sgDocsSelectCell
    ColWidths = (
      130
      90
      170
      150
      90
      100
      80
      200)
  end
end
